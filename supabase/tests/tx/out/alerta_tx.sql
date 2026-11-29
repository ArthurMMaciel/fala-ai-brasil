-- GERADO por supabase/tests/tx/build.mjs. Não editar: editar alerta_checks.sql e as migrations.
-- Migrations: 20261129200000_alerta_risco_imediato.sql
-- Execução em produção só com liberação escrita do responsável: npx supabase db query --linked < este_arquivo
-- Nada é gravado: subtransação sem COMMIT possível e exceção final. Única sobra: sequências avançadas.
do $tx$
declare
  res jsonb := '{}'::jsonb;
  falhas jsonb := '[]'::jsonb;
  u_w uuid := 'f0000000-0000-0000-0000-000000000071'; u_op uuid := 'f0000000-0000-0000-0000-000000000072'; u_c uuid := 'f0000000-0000-0000-0000-000000000073'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; v_cp uuid; v_prot text; n int; r record; v_admins int;
begin
  begin  -- trava: nada pode commitar daqui para dentro
    -- Sem lock em 3 s, falha limpa em vez de enfileirar o site atrás do DDL. (statement_timeout não se aplica: o
    -- cronômetro começa no DO, que é a instrução de topo; um SET aqui dentro não o rearma.)
    execute 'set local lock_timeout = ''3s''';

    -- 20261129200000_alerta_risco_imediato.sql (13 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129200000') then
      res := res || jsonb_build_object('20261129200000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Alerta interno à equipe quando o trabalhador marca risco imediato (ADR-0029 da sessão ia-automacao; modelo aprovado
-- pelo responsável em 2026-11-29, na sessão do Back). Depende de 20261129180000 (coluna complaints.immediate_risk e
-- set_complaint_immediate_risk, que grava true uma única vez por caso).
--   - fila: kind 'team_alert', reason 'immediate_risk', coluna complaint_id; uma linha por caso (dedupe);
--   - gatilho AFTER UPDATE OF immediate_risk em complaints: false/nulo -> true põe o alerta na fila;
--   - notification_claim ganha p_include_team_alerts (padrão false): a send-notifications publicada (v3) nunca recebe
--     o alerta; a v4 pede true. O alerta vem primeiro na reserva e vai a cada e-mail da equipe (private.platform_admins);
--   - o e-mail leva só o protocolo, que vai só à equipe: sem texto do relato, sem empresa e sem identidade.
--   - Conta no teto de 300 mensagens por dia.
-- Rollback: supabase/tests/rollback/20261129200000_rollback.sql.

set local lock_timeout = '5s'$s0$;
      execute $s0$alter table private.notification_outbox
  add column complaint_id uuid references public.complaints (id) on delete cascade$s0$;
      execute $s0$alter table private.notification_outbox drop constraint notification_outbox_kind_check$s0$;
      execute $s0$alter table private.notification_outbox drop constraint notification_outbox_check$s0$;
      execute $s0$alter table private.notification_outbox drop constraint notification_outbox_reason_check$s0$;
      execute $s0$alter table private.notification_outbox
  add constraint notification_outbox_kind_check check (kind in ('worker_update', 'company_update', 'company_notice', 'team_alert')),
  add constraint notification_outbox_check check (
    (kind = 'worker_update' and worker_id is not null and company_id is null and notice_id is null and complaint_id is null)
    or (kind = 'company_update' and company_id is not null and worker_id is null and notice_id is null and complaint_id is null)
    or (kind = 'company_notice' and notice_id is not null and company_id is not null and worker_id is null and complaint_id is null)
    or (kind = 'team_alert' and complaint_id is not null and worker_id is null and company_id is null and notice_id is null)),
  add constraint notification_outbox_reason_check check (
    (kind = 'worker_update' and reason = 'update')
    or (kind = 'company_update' and reason in ('update', 'released', 'closed', 'response_returned'))
    or (kind = 'company_notice' and reason = 'notice')
    or (kind = 'team_alert' and reason = 'immediate_risk'))$s0$;
      execute $s0$create function private.enqueue_immediate_risk()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.immediate_risk and old.immediate_risk is distinct from true then
    insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason)
    values ('team_alert', new.id, 'team_alert:immediate_risk:' || new.id, 'immediate_risk')
    on conflict (dedupe_key) do nothing;
  end if;
  return new;
end;
$$$s0$;
      execute $s0$revoke all on function private.enqueue_immediate_risk() from public, anon, authenticated, service_role$s0$;
      execute $s0$create trigger complaints_immediate_risk_alert after update of immediate_risk on public.complaints
  for each row execute function private.enqueue_immediate_risk()$s0$;
      execute $s0$-- Reserva: assinatura e retorno mudam (p_include_team_alerts e protocol): drop e create.
drop function public.notification_claim(integer, boolean)$s0$;
      execute $s0$create function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
                                          p_include_team_alerts boolean default false)
returns table (outbox_id uuid, kind text, reason text, email text, remaining_today integer, protocol text)
language plpgsql security definer set search_path = '' as $$
declare
  v_day_start timestamptz := (date_trunc('day', now() at time zone 'America/Sao_Paulo')) at time zone 'America/Sao_Paulo';
  v_remaining integer;
  v_ids uuid[];
begin
  -- Manutenção: reserva perdida (queda entre envio e marcação) e retenção.
  update private.notification_outbox set status = 'pending', claimed_at = null
  where status = 'sending' and claimed_at < now() - interval '30 minutes';
  delete from private.notification_outbox
  where status in ('sent', 'suppressed') and coalesce(sent_at, created_at) < now() - interval '90 days';

  v_remaining := 300 - coalesce((select sum(messages_sent) from private.notification_outbox
                                 where status = 'sent' and sent_at >= v_day_start), 0);
  if v_remaining <= 0 then return; end if;

  select array_agg(id) into v_ids from (
    select o.id from private.notification_outbox o
    where o.status = 'pending' and o.next_attempt_at <= now()
      and (o.kind <> 'company_notice' or coalesce(p_include_notices, false))
      and (o.kind <> 'team_alert' or coalesce(p_include_team_alerts, false))
    order by (o.kind = 'team_alert') desc, o.created_at
    limit greatest(1, least(coalesce(p_limit, 50), 200))
    for update skip locked
  ) s;
  if v_ids is null then return; end if;
  update private.notification_outbox set status = 'sending', claimed_at = now() where id = any (v_ids);

  -- Sem destinatário: 'suppressed'. Aviso de empresa que não passa na conferência fica 'approved' em company_notices.
  update private.notification_outbox o set status = 'suppressed', claimed_at = null
  where o.id = any (v_ids) and (
    (o.kind = 'worker_update' and not exists (
       select 1 from public.workers w join auth.users u on u.id = w.user_id
       where w.id = o.worker_id and w.email_updates and u.email is not null))
    or (o.kind = 'company_update' and not exists (
       select 1 from public.company_users cu join auth.users u on u.id = cu.user_id
       where cu.company_id = o.company_id and cu.verification_status = 'verified' and u.email is not null))
    or (o.kind = 'company_notice' and private.company_notice_destination(o.notice_id) is null)
    or (o.kind = 'team_alert' and not exists (
       select 1 from private.platform_admins a join auth.users u on u.id = a.user_id where u.email is not null)));

  return query
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining, null::text
  from private.notification_outbox o
  join public.workers w on w.id = o.worker_id
  join auth.users u on u.id = w.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'worker_update' and w.email_updates and u.email is not null
  union all
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining, null::text
  from private.notification_outbox o
  join public.company_users cu on cu.company_id = o.company_id and cu.verification_status = 'verified'
  join auth.users u on u.id = cu.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'company_update' and u.email is not null
  union all
  select o.id, o.kind, o.reason, lower(private.company_notice_destination(o.notice_id)), v_remaining, null::text
  from private.notification_outbox o
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'company_notice'
  union all
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining, c.protocol
  from private.notification_outbox o
  join public.complaints c on c.id = o.complaint_id
  cross join private.platform_admins a
  join auth.users u on u.id = a.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'team_alert' and u.email is not null;
end;
$$$s0$;
      execute $s0$revoke all on function public.notification_claim(integer, boolean, boolean) from public, anon, authenticated$s0$;
      execute $s0$grant execute on function public.notification_claim(integer, boolean, boolean) to service_role$s0$;
      res := res || jsonb_build_object('20261129200000', 'aplicada na transação de teste');
    end if;

    -- Verificações (alerta_checks.sql)
    -- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000071'; u_op uuid := 'f0000000-0000-0000-0000-000000000072'; u_c uuid := 'f0000000-0000-0000-0000-000000000073'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; v_cp uuid; v_prot text; n int; r record; v_admins int;
    -- Verificações de 20261129200000 (alerta de risco imediato à equipe). Precisa de 20261129180000 (coluna
    -- complaints.immediate_risk). CPF de teste só na transação; contas .invalid. Tudo desfeito no fim.
    if exists (select 1 from public.workers where cpf = '27182818205') or exists (select 1 from public.companies where cnpj = '98765007987610') then
      raise exception 'Valor de teste já existe; troque o CPF/CNPJ do teste.'; end if;
    insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
    ('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-al-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx Alerta Trabalhador', 'cpf', '27182818205', 'address', addr)), now(), now()),
    ('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-al-op@teste.invalid', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-al-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx Alerta Empresa Ltda', 'cnpj', '98765007987610', 'address', addr)), now(), now());
    insert into private.platform_admins (user_id) values (u_op);
    select company_id into v_co from public.company_users where user_id = u_c;
    select count(*) into v_admins from private.platform_admins a join auth.users u on u.id = a.user_id where u.email is not null;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
    v_cp := public.create_complaint(jsonb_build_object('company_id', v_co, 'category', 'Carga de trabalho',
      'title', 'Tx alerta', 'original_content', 'Tx relato.', 'shared_content', 'Tx relato.'), true);
    execute 'reset role';
    select protocol into v_prot from public.complaints where id = v_cp;
    if exists (select 1 from private.notification_outbox where complaint_id = v_cp) then falhas := falhas || jsonb_build_object('alerta sem risco marcado', true); end if;
    
    -- Risco marcado: um alerta na fila; marcar de novo não duplica.
    update public.complaints set immediate_risk = true where id = v_cp;
    update public.complaints set immediate_risk = true where id = v_cp;
    select count(*) into n from private.notification_outbox where complaint_id = v_cp and kind = 'team_alert' and reason = 'immediate_risk' and status = 'pending';
    if n <> 1 then falhas := falhas || jsonb_build_object('alertas na fila (esperado 1)', n); end if;
    if exists (select 1 from private.notification_outbox where complaint_id = v_cp and (worker_id is not null or company_id is not null or notice_id is not null)) then
      falhas := falhas || jsonb_build_object('alerta com outro alvo', true); end if;
    -- Combinação inválida recusada.
    begin
      insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason) values ('team_alert', v_cp, 'tx:al:x', 'update');
      falhas := falhas || jsonb_build_object('alerta com motivo errado aceito', true);
    exception when check_violation then null; end;
    
    -- Reserva: a assinatura antiga saiu; sem p_include_team_alerts, nada de alerta; com, um por e-mail da equipe e com protocolo.
    if to_regprocedure('public.notification_claim(integer,boolean)') is not null then falhas := falhas || jsonb_build_object('reserva antiga continua', true); end if;
    execute 'set local role service_role';
    select count(*) into n from public.notification_claim(200, true) c where c.kind = 'team_alert';
    execute 'reset role';
    if n <> 0 then falhas := falhas || jsonb_build_object('reserva sem p_include_team_alerts entregou alerta', n); end if;
    update private.notification_outbox set status = 'pending', claimed_at = null where status = 'sending';  -- devolve o que a reserva acima pegou
    execute 'set local role service_role';
    select count(*) as linhas, count(distinct c.email) as emails, bool_and(c.protocol = v_prot) as protocolo_ok, bool_and(c.reason = 'immediate_risk') as motivo_ok
      into r from public.notification_claim(200, true, true) c where c.kind = 'team_alert';
    execute 'reset role';
    if r.linhas <> v_admins or r.emails <> v_admins or r.protocolo_ok is distinct from true or r.motivo_ok is distinct from true then
      falhas := falhas || jsonb_build_object('reserva do alerta (uma linha por e-mail da equipe, com protocolo)', jsonb_build_object('linhas', r.linhas, 'equipe', v_admins)); end if;
    -- Ninguém de fora reserva.
    execute 'set local role authenticated';
    begin perform public.notification_claim(10, true, true); falhas := falhas || jsonb_build_object('authenticated reserva a fila', true);
    exception when insufficient_privilege then null; end;
    execute 'reset role';
    res := res || jsonb_build_object('verificações do alerta de risco imediato', 'executadas');
    

    execute 'reset role';
    res := res || jsonb_build_object('falhas', falhas, 'aprovado', jsonb_array_length(falhas) = 0);
    raise exception 'RESULTADOS %', res;
  exception when others then
    if sqlerrm like 'RESULTADOS %' then raise; end if;
    raise exception 'ABORTADO (nada gravado): % [%]', sqlerrm, sqlstate;
  end;
end $tx$;
