-- GERADO por supabase/tests/tx/build.mjs. Não editar: editar teto_checks.sql e as migrations.
-- Migrations: 20261214120000_teto_avisos_resend.sql
-- Execução em produção só com liberação escrita do responsável: npx supabase db query --linked < este_arquivo
-- Nada é gravado: subtransação sem COMMIT possível e exceção final. Única sobra: sequências avançadas.
do $tx$
declare
  res jsonb := '{}'::jsonb;
  falhas jsonb := '[]'::jsonb;
  u_w uuid := 'f0000000-0000-0000-0000-000000000091'; u_op uuid := 'f0000000-0000-0000-0000-000000000092'; u_c uuid := 'f0000000-0000-0000-0000-000000000093'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; v_cp uuid; v_sent int; v_fill int; n int; v_rem int;
begin
  begin  -- trava: nada pode commitar daqui para dentro
    -- Sem lock em 3 s, falha limpa em vez de enfileirar o site atrás do DDL. (statement_timeout não se aplica: o
    -- cronômetro começa no DO, que é a instrução de topo; um SET aqui dentro não o rearma.)
    execute 'set local lock_timeout = ''3s''';

    -- 20261214120000_teto_avisos_resend.sql (2 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261214120000') then
      res := res || jsonb_build_object('20261214120000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Teto diário da fila de avisos ajustado ao plano gratuito do Resend (ADR-0020, revisão de 2026-12-14).
--   - O Resend gratuito permite 100 e-mails por dia e 3.000 por mês, contando enviados e recebidos, com o dia virando à
--     meia-noite UTC (https://resend.com/docs/knowledge-base/account-quotas-and-limits, conferido em 2026-12-14).
--   - Os e-mails do Auth (confirmação de cadastro, senha, troca de e-mail) saem pela mesma conta. Por isso a fila fica
--     com 60 por dia, e sobram 40 para o Auth e eventuais respostas recebidas.
--   - O dia do teto passa a ser o dia UTC, igual ao do Resend. No dia de Brasília, um dia UTC pegaria parte de dois dias
--     da fila e poderia somar até o dobro do teto.
--   - Só public.notification_claim muda: mesma assinatura, mesmo retorno, mesmas permissões (create or replace).
--   - 3.000 por mês dá 100 por dia: com 60 da fila mais o Auth, o mês fecha perto do limite só se o teto encher todo dia.
-- Rollback: supabase/tests/rollback/20261214120000_rollback.sql (volta 300 e o dia de Brasília).

set local lock_timeout = '5s'$s0$;
      execute $s0$create or replace function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
                                          p_include_team_alerts boolean default false)
returns table (outbox_id uuid, kind text, reason text, email text, remaining_today integer, protocol text)
language plpgsql security definer set search_path = '' as $$
declare
  v_day_start timestamptz := (date_trunc('day', now() at time zone 'UTC')) at time zone 'UTC';  -- dia do Resend (meia-noite UTC)
  v_remaining integer;
  v_ids uuid[];
begin
  -- Manutenção: reserva perdida (queda entre envio e marcação) e retenção.
  update private.notification_outbox set status = 'pending', claimed_at = null
  where status = 'sending' and claimed_at < now() - interval '30 minutes';
  delete from private.notification_outbox
  where status in ('sent', 'suppressed') and coalesce(sent_at, created_at) < now() - interval '90 days';

  v_remaining := 60 - coalesce((select sum(messages_sent) from private.notification_outbox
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
      res := res || jsonb_build_object('20261214120000', 'aplicada na transação de teste');
    end if;

    -- Verificações (teto_checks.sql)
    -- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000091'; u_op uuid := 'f0000000-0000-0000-0000-000000000092'; u_c uuid := 'f0000000-0000-0000-0000-000000000093'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; v_cp uuid; v_sent int; v_fill int; n int; v_rem int;
    -- Verificações de 20261214120000 (teto de 60 por dia UTC na fila de avisos). Usa o alerta de risco imediato
    -- (20261129200000) para ter uma linha pendente. CPF e CNPJ de teste só na transação; contas .invalid. Tudo desfeito.
    if exists (select 1 from public.workers where cpf = '27182818205') or exists (select 1 from public.companies where cnpj = '98765005987621') then
      raise exception 'Valor de teste já existe; troque o CPF/CNPJ do teste.'; end if;
    insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
    ('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-teto-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx Teto Trabalhador', 'cpf', '27182818205', 'address', addr)), now(), now()),
    ('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-teto-op@teste.invalid', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-teto-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx Teto Empresa Ltda', 'cnpj', '98765005987621', 'address', addr)), now(), now());
    insert into private.platform_admins (user_id) values (u_op);
    select company_id into v_co from public.company_users where user_id = u_c;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
    v_cp := public.create_complaint(jsonb_build_object('company_id', v_co, 'category', 'Carga de trabalho',
      'title', 'Tx teto', 'original_content', 'Tx relato.', 'shared_content', 'Tx relato.'), true);
    perform public.set_complaint_immediate_risk(v_cp, true);  -- põe um alerta pendente na fila
    execute 'reset role';
    
    -- O que a produção já enviou hoje (dia UTC) entra na conta; o teste completa até 59 e depois até 60.
    select coalesce(sum(messages_sent), 0) into v_sent from private.notification_outbox
    where status = 'sent' and sent_at >= (date_trunc('day', now() at time zone 'UTC')) at time zone 'UTC';
    v_fill := 59 - v_sent;
    if v_fill < 0 then
      res := res || jsonb_build_object('teto', 'produção já passou de 59 hoje; verificação de comportamento pulada');
    else
      if v_fill > 0 then
        insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason, status, sent_at, messages_sent)
        values ('team_alert', v_cp, 'tx:teto:enchimento', 'immediate_risk', 'sent', now(), v_fill);
      end if;
      execute 'set local role service_role';
      select count(*), min(c.remaining_today) into n, v_rem from public.notification_claim(200, true, true) c;
      execute 'reset role';
      if n < 1 or v_rem <> 1 then falhas := falhas || jsonb_build_object('com 59 enviados hoje: esperado restante 1', jsonb_build_object('linhas', n, 'restante', v_rem)); end if;
      update private.notification_outbox set status = 'pending', claimed_at = null where status = 'sending';  -- devolve a reserva
      insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason, status, sent_at, messages_sent)
      values ('team_alert', v_cp, 'tx:teto:ultimo', 'immediate_risk', 'sent', now(), 1);
      execute 'set local role service_role';
      select count(*) into n from public.notification_claim(200, true, true);
      execute 'reset role';
      if n <> 0 then falhas := falhas || jsonb_build_object('com 60 enviados hoje: esperado nada reservado', n); end if;
    end if;
    
    -- Envio de ontem (dia UTC) não conta no teto de hoje.
    update private.notification_outbox set sent_at = (date_trunc('day', now() at time zone 'UTC')) at time zone 'UTC' - interval '1 minute'
    where dedupe_key in ('tx:teto:enchimento', 'tx:teto:ultimo');
    execute 'set local role service_role';
    select count(*), min(c.remaining_today) into n, v_rem from public.notification_claim(200, true, true) c;
    execute 'reset role';
    if n < 1 or v_rem <> 60 - v_sent then falhas := falhas || jsonb_build_object('envio de ontem (UTC) contou hoje', jsonb_build_object('linhas', n, 'restante', v_rem, 'enviados_hoje', v_sent)); end if;
    -- Ninguém de fora reserva.
    execute 'set local role authenticated';
    begin perform public.notification_claim(10, true, true); falhas := falhas || jsonb_build_object('authenticated reserva a fila', true);
    exception when insufficient_privilege then null; end;
    execute 'reset role';
    res := res || jsonb_build_object('verificações do teto', 'executadas', 'enviados_hoje_em_producao', v_sent);
    

    execute 'reset role';
    res := res || jsonb_build_object('falhas', falhas, 'aprovado', jsonb_array_length(falhas) = 0);
    raise exception 'RESULTADOS %', res;
  exception when others then
    if sqlerrm like 'RESULTADOS %' then raise; end if;
    raise exception 'ABORTADO (nada gravado): % [%]', sqlerrm, sqlstate;
  end;
end $tx$;
