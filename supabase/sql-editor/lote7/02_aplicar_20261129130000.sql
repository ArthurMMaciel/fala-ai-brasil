-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129130000_planos_parceiro.sql. Não editar à mão.
-- Passo 02 de 02. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 02_conferir_20261129130000.sql (todas as linhas com ok = true).
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129130000') then
    raise exception 'A migration 20261129130000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129120000') then
    raise exception 'Falta a 20261129120000 (passo anterior). Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129130000_planos_parceiro.sql (9 instruções) ========
-- Planos de parceiro: de 3 para 2 (decisão do responsável de 2026-11-29, mapeamento aprovado na sessão do Back).
--   Presença no Hub (partner-presence): R$ 65,00/mês, mesmos direitos de hoje.
--   Destaque no Hub (partner-highlight, novo): R$ 99,00/mês, com o que Profissional e Nacional liberam hoje (conteúdo
--   no perfil e destaque no diretório).
--   Profissional e Nacional: inativos (plans.active = false), sem apagar; não podem ser escolhidos em cadastro novo.
--   Assinaturas existentes nesses dois planos passam para Destaque, mantendo situação e datas.
--   Trial do parceiro: 90 dias no plano escolhido (era um mês). Patrocinador não muda.
-- Rollback: supabase/tests/rollback/20261129130000_rollback.sql.

set local lock_timeout = '5s';

alter table public.plans add column active boolean not null default true;
update public.plans set name = 'Presença no Hub', monthly_cents = 6500 where id = 'partner-presence';
insert into public.plans (id, audience, name, monthly_cents) values ('partner-highlight', 'partner', 'Destaque no Hub', 9900);
update public.plans set active = false where id in ('partner-professional', 'partner-national');
update public.subscriptions set plan_id = 'partner-highlight' where plan_id in ('partner-professional', 'partner-national');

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

-- Destaque herda os direitos de Profissional e Nacional (os códigos antigos ficam na lista por segurança, sem uso).
create or replace function public.partner_has_content_plan(p_partner uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions s
                 where s.partner_id = p_partner and s.plan_id in ('partner-highlight', 'partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'));
$$;

create or replace function public.list_partner_directory()
returns table (id uuid, display_name text, specialty text, description text, avatar_path text, city text, state text, requested boolean, featured boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.display_name, p.specialty, p.description, m.storage_path, a.city, a.state,
         exists (select 1 from public.partner_connections pc join public.company_users cu on cu.company_id = pc.company_id
                 where pc.partner_id = p.id and cu.user_id = auth.uid()),
         exists (select 1 from public.subscriptions s
                 where s.partner_id = p.id and s.plan_id in ('partner-highlight', 'partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'))
  from public.partners p
  join public.addresses a on a.id = p.address_id
  left join public.media m on m.id = p.avatar_media_id
  where exists (select 1 from public.company_users cu where cu.user_id = auth.uid())
  order by p.display_name;
$$;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129130000', 'planos_parceiro', array[
$s0$-- Planos de parceiro: de 3 para 2 (decisão do responsável de 2026-11-29, mapeamento aprovado na sessão do Back).
--   Presença no Hub (partner-presence): R$ 65,00/mês, mesmos direitos de hoje.
--   Destaque no Hub (partner-highlight, novo): R$ 99,00/mês, com o que Profissional e Nacional liberam hoje (conteúdo
--   no perfil e destaque no diretório).
--   Profissional e Nacional: inativos (plans.active = false), sem apagar; não podem ser escolhidos em cadastro novo.
--   Assinaturas existentes nesses dois planos passam para Destaque, mantendo situação e datas.
--   Trial do parceiro: 90 dias no plano escolhido (era um mês). Patrocinador não muda.
-- Rollback: supabase/tests/rollback/20261129130000_rollback.sql.

set local lock_timeout = '5s'$s0$,
$s0$alter table public.plans add column active boolean not null default true$s0$,
$s0$update public.plans set name = 'Presença no Hub', monthly_cents = 6500 where id = 'partner-presence'$s0$,
$s0$insert into public.plans (id, audience, name, monthly_cents) values ('partner-highlight', 'partner', 'Destaque no Hub', 9900)$s0$,
$s0$update public.plans set active = false where id in ('partner-professional', 'partner-national')$s0$,
$s0$update public.subscriptions set plan_id = 'partner-highlight' where plan_id in ('partner-professional', 'partner-national')$s0$,
$s0$create or replace function private.create_subscription(p_audience public.plan_audience, p jsonb, p_company uuid, p_partner uuid, p_sponsor uuid)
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
$$$s0$,
$s0$-- Destaque herda os direitos de Profissional e Nacional (os códigos antigos ficam na lista por segurança, sem uso).
create or replace function public.partner_has_content_plan(p_partner uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions s
                 where s.partner_id = p_partner and s.plan_id in ('partner-highlight', 'partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'));
$$$s0$,
$s0$create or replace function public.list_partner_directory()
returns table (id uuid, display_name text, specialty text, description text, avatar_path text, city text, state text, requested boolean, featured boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.display_name, p.specialty, p.description, m.storage_path, a.city, a.state,
         exists (select 1 from public.partner_connections pc join public.company_users cu on cu.company_id = pc.company_id
                 where pc.partner_id = p.id and cu.user_id = auth.uid()),
         exists (select 1 from public.subscriptions s
                 where s.partner_id = p.id and s.plan_id in ('partner-highlight', 'partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'))
  from public.partners p
  join public.addresses a on a.id = p.address_id
  left join public.media m on m.id = p.avatar_media_id
  where exists (select 1 from public.company_users cu where cu.user_id = auth.uid())
  order by p.display_name;
$$$s0$
]::text[]);

commit;
