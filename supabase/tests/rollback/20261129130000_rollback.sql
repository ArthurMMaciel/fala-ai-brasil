-- Rollback de 20261129130000 (planos de parceiro). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- Volta as funções de antes e o catálogo antigo. As assinaturas em Destaque voltam para Nacional (o plano de origem
-- de cada uma não foi guardado: decisão do responsável antes de rodar). Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129130000') then
    raise exception 'A 20261129130000 não está registrada. Nada foi feito.';
  end if;
end $trava$;

-- Funções anteriores, literais.
create or replace function private.create_subscription(p_audience public.plan_audience, p jsonb, p_company uuid, p_partner uuid, p_sponsor uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_plan public.plans%rowtype;
  v_mode public.subscription_mode;
begin
  select * into v_plan from public.plans where id = p ->> 'plan_id';
  if not found or v_plan.audience <> p_audience then
    raise exception 'plano incompatível com o tipo de conta' using errcode = '22023';
  end if;
  v_mode := (p ->> 'subscription_mode')::public.subscription_mode;
  if v_mode is null then raise exception 'modalidade obrigatória' using errcode = '22023'; end if;
  -- Trial: um mês de calendário. Pagamento continua simulado (ADR-0005).
  insert into public.subscriptions (company_id, partner_id, sponsor_id, plan_id, mode, status, next_billing_at)
  values (
    p_company, p_partner, p_sponsor, v_plan.id, v_mode,
    case when v_mode = 'trial' then 'trialing'::public.subscription_status else 'pending'::public.subscription_status end,
    case when v_mode = 'trial' then now() + interval '1 month' end
  );
end;
$$;

create or replace function public.partner_has_content_plan(p_partner uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions s
                 where s.partner_id = p_partner and s.plan_id in ('partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'));
$$;

create or replace function public.list_partner_directory()
returns table (id uuid, display_name text, specialty text, description text, avatar_path text, city text, state text, requested boolean, featured boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.display_name, p.specialty, p.description, m.storage_path, a.city, a.state,
         exists (select 1 from public.partner_connections pc join public.company_users cu on cu.company_id = pc.company_id
                 where pc.partner_id = p.id and cu.user_id = auth.uid()),
         exists (select 1 from public.subscriptions s
                 where s.partner_id = p.id and s.plan_id in ('partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'))
  from public.partners p
  join public.addresses a on a.id = p.address_id
  left join public.media m on m.id = p.avatar_media_id
  where exists (select 1 from public.company_users cu where cu.user_id = auth.uid())
  order by p.display_name;
$$;

update public.subscriptions set plan_id = 'partner-national' where plan_id = 'partner-highlight';
delete from public.plans where id = 'partner-highlight';
update public.plans set name = 'Presença', monthly_cents = 24900 where id = 'partner-presence';
alter table public.plans drop column active;
delete from supabase_migrations.schema_migrations where version = '20261129130000';
commit;
