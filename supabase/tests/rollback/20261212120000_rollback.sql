-- Rollback de 20261212120000 (preços e trial do parceiro, TASK-0047). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- Volta Presença no Hub a R$ 65,00, Destaque no Hub a R$ 99,00 e o trial do parceiro novo a 90 dias.
-- Antes: voltar o front (src/domain/commercial.ts) para os mesmos valores, senão o cadastro e o banco divergem de novo.
-- Trials de parceiro criados com 60 dias enquanto a migration esteve no ar ficam com 60 (nenhuma assinatura é tocada).
-- Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261212120000') then
    raise exception 'A 20261212120000 não está registrada. Nada foi feito.';
  end if;
end $trava$;

update public.plans set monthly_cents = 6500 where id = 'partner-presence';
update public.plans set monthly_cents = 9900 where id = 'partner-highlight';

-- Função anterior (20261129130000), literal.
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
  if not v_plan.active then
    raise exception 'plano indisponível' using errcode = '22023';
  end if;
  v_mode := (p ->> 'subscription_mode')::public.subscription_mode;
  if v_mode is null then raise exception 'modalidade obrigatória' using errcode = '22023'; end if;
  -- Trial: 90 dias para parceiro (2026-11-29); um mês de calendário para os demais. Pagamento continua simulado (ADR-0005).
  insert into public.subscriptions (company_id, partner_id, sponsor_id, plan_id, mode, status, next_billing_at)
  values (
    p_company, p_partner, p_sponsor, v_plan.id, v_mode,
    case when v_mode = 'trial' then 'trialing'::public.subscription_status else 'pending'::public.subscription_status end,
    case when v_mode = 'trial' then now() + case when p_audience = 'partner' then interval '90 days' else interval '1 month' end end
  );
end;
$$;

delete from supabase_migrations.schema_migrations where version = '20261212120000';
commit;
