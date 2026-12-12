-- Preços e trial do parceiro iguais aos da página Parceiros (TASK-0047; página mudada no PR 31, revisão Page RH 02).
--   Presença no Hub (partner-presence): R$ 65,00 -> R$ 109,00/mês.
--   Destaque no Hub (partner-highlight): R$ 99,00 -> R$ 149,00/mês.
--   Trial do parceiro novo: 90 -> 60 dias. Patrocinador e empresa não mudam.
-- Assinaturas que já existem: nenhuma linha de public.subscriptions é tocada. Trials em curso mantêm o next_billing_at
-- já gravado (90 dias). O preço não fica na assinatura: quem já assina passa a ver o valor novo do plano. O pagamento
-- continua simulado (ADR-0005). Decisão do responsável registrada na TASK-0047.
-- Rollback: supabase/tests/rollback/20261212120000_rollback.sql.

set local lock_timeout = '5s';

update public.plans set monthly_cents = 10900 where id = 'partner-presence';
update public.plans set monthly_cents = 14900 where id = 'partner-highlight';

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
  -- Trial: 60 dias para parceiro (2026-12-12, TASK-0047; eram 90); um mês de calendário para os demais.
  -- Pagamento continua simulado (ADR-0005). O front usa o mesmo prazo em src/domain/commercial.ts (partnerTrialDays).
  insert into public.subscriptions (company_id, partner_id, sponsor_id, plan_id, mode, status, next_billing_at)
  values (
    p_company, p_partner, p_sponsor, v_plan.id, v_mode,
    case when v_mode = 'trial' then 'trialing'::public.subscription_status else 'pending'::public.subscription_status end,
    case when v_mode = 'trial' then now() + case when p_audience = 'partner' then interval '60 days' else interval '1 month' end end
  );
end;
$$;
