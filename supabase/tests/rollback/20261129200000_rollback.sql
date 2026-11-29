-- Rollback de 20261129200000 (alerta de risco imediato à equipe). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- Volta a reserva de 20261126130000 e apaga da fila os alertas ainda não enviados. Antes: publicar de novo a
-- send-notifications v3 (a v4 cai sozinha na chamada antiga). Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129200000') then
    raise exception 'A 20261129200000 não está registrada. Nada foi feito.';
  end if;
  if exists (select 1 from private.notification_outbox where kind = 'team_alert' and status = 'sending') then
    raise exception 'Há alerta em envio agora. Espere alguns minutos e rode de novo. Nada foi feito.';
  end if;
end $trava$;

drop trigger complaints_immediate_risk_alert on public.complaints;
drop function private.enqueue_immediate_risk();
delete from private.notification_outbox where kind = 'team_alert';
drop function public.notification_claim(integer, boolean, boolean);

-- Reserva de 20261126130000, literal.
create function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false)
returns table (outbox_id uuid, kind text, reason text, email text, remaining_today integer)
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
    order by o.created_at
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
    or (o.kind = 'company_notice' and private.company_notice_destination(o.notice_id) is null));

  return query
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining
  from private.notification_outbox o
  join public.workers w on w.id = o.worker_id
  join auth.users u on u.id = w.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'worker_update' and w.email_updates and u.email is not null
  union all
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining
  from private.notification_outbox o
  join public.company_users cu on cu.company_id = o.company_id and cu.verification_status = 'verified'
  join auth.users u on u.id = cu.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'company_update' and u.email is not null
  union all
  select o.id, o.kind, o.reason, lower(private.company_notice_destination(o.notice_id)), v_remaining
  from private.notification_outbox o
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'company_notice';
end;
$$;

revoke all on function public.notification_claim(integer, boolean) from public, anon, authenticated;
grant execute on function public.notification_claim(integer, boolean) to service_role;

alter table private.notification_outbox drop constraint notification_outbox_reason_check;
alter table private.notification_outbox drop constraint notification_outbox_check;
alter table private.notification_outbox drop constraint notification_outbox_kind_check;
alter table private.notification_outbox drop column complaint_id;
alter table private.notification_outbox
  add constraint notification_outbox_kind_check check (kind in ('worker_update', 'company_update', 'company_notice')),
  add constraint notification_outbox_check check (
    (kind = 'worker_update' and worker_id is not null and company_id is null and notice_id is null)
    or (kind = 'company_update' and company_id is not null and worker_id is null and notice_id is null)
    or (kind = 'company_notice' and notice_id is not null and company_id is not null and worker_id is null)),
  add constraint notification_outbox_reason_check check (
    (kind = 'worker_update' and reason = 'update')
    or (kind = 'company_update' and reason in ('update', 'released', 'closed', 'response_returned'))
    or (kind = 'company_notice' and reason = 'notice'));
delete from supabase_migrations.schema_migrations where version = '20261129200000';
commit;
