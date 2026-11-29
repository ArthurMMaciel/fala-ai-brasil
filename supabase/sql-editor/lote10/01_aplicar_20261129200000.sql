-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129200000_alerta_risco_imediato.sql. Não editar à mão.
-- Passo 01 de 01. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261129200000.sql (todas as linhas com ok = true).
-- AVISO: depois deste passo, publique a send-notifications v4; sem ela, os alertas ficam na fila e não saem.
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129200000') then
    raise exception 'A migration 20261129200000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129180000') then
    raise exception 'Falta a 20261129180000 (passo anterior). Nada foi feito.';
  end if;
  if not exists (select 1 from private.platform_admins) then
    raise exception 'Ninguém na equipe (private.platform_admins). Rode o passo 00 antes: sem equipe, as respostas ficariam presas em revisão. Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129200000_alerta_risco_imediato.sql (13 instruções) ========
-- Alerta interno à equipe quando o trabalhador marca risco imediato (ADR-0029 da sessão ia-automacao; modelo aprovado
-- pelo responsável em 2026-11-29, na sessão do Back). Depende de 20261129180000 (coluna complaints.immediate_risk e
-- set_complaint_immediate_risk, que grava true uma única vez por caso).
--   - fila: kind 'team_alert', reason 'immediate_risk', coluna complaint_id; uma linha por caso (dedupe);
--   - gatilho AFTER UPDATE OF immediate_risk em complaints: false/nulo -> true põe o alerta na fila;
--   - notification_claim ganha p_include_team_alerts (padrão false): a send-notifications publicada (v3) nunca recebe
--     o alerta; a v4 pede true. O alerta vem primeiro na reserva e vai a cada e-mail da equipe (private.platform_admins);
--   - o e-mail leva só o protocolo, que vai só à equipe: sem texto do relato, sem empresa e sem identidade.
--   - Conta no teto de 300 mensagens por dia.
-- Rollback: supabase/tests/rollback/20261129200000_rollback.sql.

set local lock_timeout = '5s';

alter table private.notification_outbox
  add column complaint_id uuid references public.complaints (id) on delete cascade;
alter table private.notification_outbox drop constraint notification_outbox_kind_check;
alter table private.notification_outbox drop constraint notification_outbox_check;
alter table private.notification_outbox drop constraint notification_outbox_reason_check;
alter table private.notification_outbox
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
    or (kind = 'team_alert' and reason = 'immediate_risk'));

create function private.enqueue_immediate_risk()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.immediate_risk and old.immediate_risk is distinct from true then
    insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason)
    values ('team_alert', new.id, 'team_alert:immediate_risk:' || new.id, 'immediate_risk')
    on conflict (dedupe_key) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function private.enqueue_immediate_risk() from public, anon, authenticated, service_role;
create trigger complaints_immediate_risk_alert after update of immediate_risk on public.complaints
  for each row execute function private.enqueue_immediate_risk();

-- Reserva: assinatura e retorno mudam (p_include_team_alerts e protocol): drop e create.
drop function public.notification_claim(integer, boolean);
create function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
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
$$;

revoke all on function public.notification_claim(integer, boolean, boolean) from public, anon, authenticated;
grant execute on function public.notification_claim(integer, boolean, boolean) to service_role;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129200000', 'alerta_risco_imediato', array[
$s0$-- Alerta interno à equipe quando o trabalhador marca risco imediato (ADR-0029 da sessão ia-automacao; modelo aprovado
-- pelo responsável em 2026-11-29, na sessão do Back). Depende de 20261129180000 (coluna complaints.immediate_risk e
-- set_complaint_immediate_risk, que grava true uma única vez por caso).
--   - fila: kind 'team_alert', reason 'immediate_risk', coluna complaint_id; uma linha por caso (dedupe);
--   - gatilho AFTER UPDATE OF immediate_risk em complaints: false/nulo -> true põe o alerta na fila;
--   - notification_claim ganha p_include_team_alerts (padrão false): a send-notifications publicada (v3) nunca recebe
--     o alerta; a v4 pede true. O alerta vem primeiro na reserva e vai a cada e-mail da equipe (private.platform_admins);
--   - o e-mail leva só o protocolo, que vai só à equipe: sem texto do relato, sem empresa e sem identidade.
--   - Conta no teto de 300 mensagens por dia.
-- Rollback: supabase/tests/rollback/20261129200000_rollback.sql.

set local lock_timeout = '5s'$s0$,
$s0$alter table private.notification_outbox
  add column complaint_id uuid references public.complaints (id) on delete cascade$s0$,
$s0$alter table private.notification_outbox drop constraint notification_outbox_kind_check$s0$,
$s0$alter table private.notification_outbox drop constraint notification_outbox_check$s0$,
$s0$alter table private.notification_outbox drop constraint notification_outbox_reason_check$s0$,
$s0$alter table private.notification_outbox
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
    or (kind = 'team_alert' and reason = 'immediate_risk'))$s0$,
$s0$create function private.enqueue_immediate_risk()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.immediate_risk and old.immediate_risk is distinct from true then
    insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason)
    values ('team_alert', new.id, 'team_alert:immediate_risk:' || new.id, 'immediate_risk')
    on conflict (dedupe_key) do nothing;
  end if;
  return new;
end;
$$$s0$,
$s0$revoke all on function private.enqueue_immediate_risk() from public, anon, authenticated, service_role$s0$,
$s0$create trigger complaints_immediate_risk_alert after update of immediate_risk on public.complaints
  for each row execute function private.enqueue_immediate_risk()$s0$,
$s0$-- Reserva: assinatura e retorno mudam (p_include_team_alerts e protocol): drop e create.
drop function public.notification_claim(integer, boolean)$s0$,
$s0$create function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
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
$$$s0$,
$s0$revoke all on function public.notification_claim(integer, boolean, boolean) from public, anon, authenticated$s0$,
$s0$grant execute on function public.notification_claim(integer, boolean, boolean) to service_role$s0$
]::text[]);

commit;
