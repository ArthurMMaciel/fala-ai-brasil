-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261214120000_teto_avisos_resend.sql. Não editar à mão.
-- Passo 01 de 01. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261214120000.sql (todas as linhas com ok = true).
-- AVISO: a partir deste passo, a fila envia no máximo 60 avisos por dia (dia UTC); o que passar espera o dia seguinte.
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261214120000') then
    raise exception 'A migration 20261214120000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261212120000') then
    raise exception 'Falta a 20261212120000 (passo anterior). Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261214120000_teto_avisos_resend.sql (2 instruções) ========
-- Teto diário da fila de avisos ajustado ao plano gratuito do Resend (ADR-0020, revisão de 2026-12-14).
--   - O Resend gratuito permite 100 e-mails por dia e 3.000 por mês, contando enviados e recebidos, com o dia virando à
--     meia-noite UTC (https://resend.com/docs/knowledge-base/account-quotas-and-limits, conferido em 2026-12-14).
--   - Os e-mails do Auth (confirmação de cadastro, senha, troca de e-mail) saem pela mesma conta. Por isso a fila fica
--     com 60 por dia, e sobram 40 para o Auth e eventuais respostas recebidas.
--   - O dia do teto passa a ser o dia UTC, igual ao do Resend. No dia de Brasília, um dia UTC pegaria parte de dois dias
--     da fila e poderia somar até o dobro do teto.
--   - Só public.notification_claim muda: mesma assinatura, mesmo retorno, mesmas permissões (create or replace).
--   - 3.000 por mês dá 100 por dia: com 60 da fila mais o Auth, o mês fecha perto do limite só se o teto encher todo dia.
-- Rollback: supabase/tests/rollback/20261214120000_rollback.sql (volta 300 e o dia de Brasília).

set local lock_timeout = '5s';

create or replace function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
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
$$;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261214120000', 'teto_avisos_resend', array[
$s0$-- Teto diário da fila de avisos ajustado ao plano gratuito do Resend (ADR-0020, revisão de 2026-12-14).
--   - O Resend gratuito permite 100 e-mails por dia e 3.000 por mês, contando enviados e recebidos, com o dia virando à
--     meia-noite UTC (https://resend.com/docs/knowledge-base/account-quotas-and-limits, conferido em 2026-12-14).
--   - Os e-mails do Auth (confirmação de cadastro, senha, troca de e-mail) saem pela mesma conta. Por isso a fila fica
--     com 60 por dia, e sobram 40 para o Auth e eventuais respostas recebidas.
--   - O dia do teto passa a ser o dia UTC, igual ao do Resend. No dia de Brasília, um dia UTC pegaria parte de dois dias
--     da fila e poderia somar até o dobro do teto.
--   - Só public.notification_claim muda: mesma assinatura, mesmo retorno, mesmas permissões (create or replace).
--   - 3.000 por mês dá 100 por dia: com 60 da fila mais o Auth, o mês fecha perto do limite só se o teto encher todo dia.
-- Rollback: supabase/tests/rollback/20261214120000_rollback.sql (volta 300 e o dia de Brasília).

set local lock_timeout = '5s'$s0$,
$s0$create or replace function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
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
$$$s0$
]::text[]);

commit;
