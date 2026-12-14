-- Rollback de 20261214120000 (teto da fila de avisos). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- Volta o teto de 300 por dia no dia de Brasília (versão de 20261129200000). Só faz sentido se os avisos voltarem ao
-- Gmail: no Resend gratuito, 300 por dia passa do limite de 100. Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261214120000') then
    raise exception 'A 20261214120000 não está registrada. Nada foi feito.';
  end if;
end $trava$;

create or replace function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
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

delete from supabase_migrations.schema_migrations where version = '20261214120000';
commit;
