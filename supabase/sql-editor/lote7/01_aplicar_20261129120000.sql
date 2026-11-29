-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129120000_formulario_contato_campos.sql. Não editar à mão.
-- Passo 01 de 02. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261129120000.sql (todas as linhas com ok = true).
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129120000') then
    raise exception 'A migration 20261129120000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261127140000') then
    raise exception 'Falta a 20261127140000 (passo anterior). Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129120000_formulario_contato_campos.sql (10 instruções) ========
-- Formulário de contato com campos por perfil (decisão do responsável de 2026-11-29, modelo aprovado na sessão do Back).
-- Empresa: cidade/UF, cargo de quem pede e faixa de colaboradores (opcional). Parceiro: área de especialização,
-- cidade/UF, modalidade (presencial, remoto, ambos) e plano de interesse (Presença ou Destaque no Hub). Todos: assunto
-- (contato, pedido de relatório, pedido de proposta, hub de especialistas, gestão continuada).
-- Os campos novos são opcionais no banco e validados quando vierem: o front em produção continua funcionando até o
-- push do Front, que os torna obrigatórios na tela. Armadilha antispam e 1 pedido por e-mail a cada 15 min mantidos.
-- Rollback: supabase/tests/rollback/20261129120000_rollback.sql.

set local lock_timeout = '5s';

alter table public.contact_solicitations
  add column subject text not null default 'contact' check (subject in ('contact', 'report_request', 'proposal_request', 'specialists_hub', 'continuous_management')),
  add column city text check (city is null or char_length(city) between 2 and 80),
  add column state text check (state is null or state in ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO')),
  add column job_title text check (job_title is null or char_length(job_title) between 2 and 80),
  add column employee_range text check (employee_range is null or employee_range in ('1-9', '10-49', '50-99', '100-499', '500+')),
  add column specialty text check (specialty is null or char_length(specialty) between 2 and 80),
  add column service_mode text check (service_mode is null or service_mode in ('in_person', 'remote', 'both')),
  add column plan_interest text check (plan_interest is null or plan_interest in ('partner-presence', 'partner-highlight')),
  -- Campo de empresa só em pedido de empresa; campo de parceiro só em pedido de parceiro.
  add constraint contact_solicitations_profile_fields check (
    (profile = 'company' or (job_title is null and employee_range is null))
    and (profile = 'partner' or (specialty is null and service_mode is null and plan_interest is null))
    and (profile in ('company', 'partner') or (city is null and state is null)));

-- A assinatura muda (parâmetros novos, todos com padrão): drop e create, para não haver duas versões ambíguas.
drop function public.submit_contact_solicitation(text, text, text, text, text, text, text);
create function public.submit_contact_solicitation(
  p_profile text, p_origin text, p_name text, p_email text, p_phone text, p_organization text default null,
  p_website text default null, p_subject text default null, p_city text default null, p_state text default null,
  p_job_title text default null, p_employee_range text default null, p_specialty text default null,
  p_service_mode text default null, p_plan_interest text default null
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_org text := nullif(btrim(coalesce(p_organization, '')), '');
  v_subject text := coalesce(nullif(btrim(coalesce(p_subject, '')), ''), 'contact');
  v_city text := nullif(btrim(coalesce(p_city, '')), '');
  v_state text := nullif(upper(btrim(coalesce(p_state, ''))), '');
  v_job text := nullif(btrim(coalesce(p_job_title, '')), '');
  v_range text := nullif(btrim(coalesce(p_employee_range, '')), '');
  v_spec text := nullif(btrim(coalesce(p_specialty, '')), '');
  v_mode text := nullif(btrim(coalesce(p_service_mode, '')), '');
  v_plan text := nullif(btrim(coalesce(p_plan_interest, '')), '');
begin
  -- Honeypot: mesma resposta de sucesso para não alimentar automações.
  if nullif(btrim(coalesce(p_website, '')), '') is not null then return; end if;
  if p_profile not in ('worker', 'company', 'partner', 'sponsor')
     or p_origin not in ('worker', 'company', 'partner', 'intelligence', 'sponsor')
     or (p_origin = 'intelligence' and p_profile <> 'company')
     or (p_origin <> 'intelligence' and p_origin <> p_profile)
     or char_length(v_name) not between 2 and 120
     or char_length(v_email) not between 5 and 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or v_phone !~ '^[0-9]{10,11}$'
     or (v_org is not null and char_length(v_org) not between 2 and 120)
     or v_subject not in ('contact', 'report_request', 'proposal_request', 'specialists_hub', 'continuous_management')
     or (v_city is not null and char_length(v_city) not between 2 and 80)
     or (v_state is not null and v_state not in ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'))
     or (v_job is not null and char_length(v_job) not between 2 and 80)
     or (v_range is not null and v_range not in ('1-9', '10-49', '50-99', '100-499', '500+'))
     or (v_spec is not null and char_length(v_spec) not between 2 and 80)
     or (v_mode is not null and v_mode not in ('in_person', 'remote', 'both'))
     or (v_plan is not null and v_plan not in ('partner-presence', 'partner-highlight'))
     or (p_profile <> 'company' and (v_job is not null or v_range is not null))
     or (p_profile <> 'partner' and (v_spec is not null or v_mode is not null or v_plan is not null))
     or (p_profile not in ('company', 'partner') and (v_city is not null or v_state is not null))
  then raise exception 'dados de contato inválidos' using errcode = '22023'; end if;

  -- Uma solicitação por endereço em 15 minutos; não revela se o e-mail já consta.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_email, 0));
  if exists (select 1 from public.contact_solicitations where email = v_email and created_at > now() - interval '15 minutes') then return; end if;
  insert into public.contact_solicitations (profile, landing_origin, full_name, email, phone, organization_name, subject,
                                            city, state, job_title, employee_range, specialty, service_mode, plan_interest)
  values (p_profile, p_origin, v_name, v_email, v_phone, v_org, v_subject,
          v_city, v_state, v_job, v_range, v_spec, v_mode, v_plan);
end;
$$;
revoke all on function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text) to anon, authenticated;

-- Lista da Operação com os campos novos (o retorno muda: drop e create).
drop function public.list_contact_solicitations(text, text);
create function public.list_contact_solicitations(p_status text default null, p_profile text default null)
returns table (id uuid, profile text, landing_origin text, full_name text, email text, phone text,
  organization_name text, status text, created_at timestamptz, contacted_at timestamptz, subject text, city text,
  state text, job_title text, employee_range text, specialty text, service_mode text, plan_interest text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_status is not null and p_status not in ('waiting_contact', 'contacted') then raise exception 'filtro inválido' using errcode = '22023'; end if;
  if p_profile is not null and p_profile not in ('worker', 'company', 'partner', 'sponsor') then raise exception 'filtro inválido' using errcode = '22023'; end if;
  return query
    select c.id, c.profile, c.landing_origin, c.full_name, c.email, c.phone, c.organization_name,
      c.status, c.created_at, c.contacted_at, c.subject, c.city, c.state, c.job_title, c.employee_range,
      c.specialty, c.service_mode, c.plan_interest
    from public.contact_solicitations c
    where (p_status is null or c.status = p_status) and (p_profile is null or c.profile = p_profile)
    order by c.created_at desc limit 200;
end;
$$;
revoke all on function public.list_contact_solicitations(text, text) from public, anon;
grant execute on function public.list_contact_solicitations(text, text) to authenticated;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129120000', 'formulario_contato_campos', array[
$s0$-- Formulário de contato com campos por perfil (decisão do responsável de 2026-11-29, modelo aprovado na sessão do Back).
-- Empresa: cidade/UF, cargo de quem pede e faixa de colaboradores (opcional). Parceiro: área de especialização,
-- cidade/UF, modalidade (presencial, remoto, ambos) e plano de interesse (Presença ou Destaque no Hub). Todos: assunto
-- (contato, pedido de relatório, pedido de proposta, hub de especialistas, gestão continuada).
-- Os campos novos são opcionais no banco e validados quando vierem: o front em produção continua funcionando até o
-- push do Front, que os torna obrigatórios na tela. Armadilha antispam e 1 pedido por e-mail a cada 15 min mantidos.
-- Rollback: supabase/tests/rollback/20261129120000_rollback.sql.

set local lock_timeout = '5s'$s0$,
$s0$alter table public.contact_solicitations
  add column subject text not null default 'contact' check (subject in ('contact', 'report_request', 'proposal_request', 'specialists_hub', 'continuous_management')),
  add column city text check (city is null or char_length(city) between 2 and 80),
  add column state text check (state is null or state in ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO')),
  add column job_title text check (job_title is null or char_length(job_title) between 2 and 80),
  add column employee_range text check (employee_range is null or employee_range in ('1-9', '10-49', '50-99', '100-499', '500+')),
  add column specialty text check (specialty is null or char_length(specialty) between 2 and 80),
  add column service_mode text check (service_mode is null or service_mode in ('in_person', 'remote', 'both')),
  add column plan_interest text check (plan_interest is null or plan_interest in ('partner-presence', 'partner-highlight')),
  -- Campo de empresa só em pedido de empresa; campo de parceiro só em pedido de parceiro.
  add constraint contact_solicitations_profile_fields check (
    (profile = 'company' or (job_title is null and employee_range is null))
    and (profile = 'partner' or (specialty is null and service_mode is null and plan_interest is null))
    and (profile in ('company', 'partner') or (city is null and state is null)))$s0$,
$s0$-- A assinatura muda (parâmetros novos, todos com padrão): drop e create, para não haver duas versões ambíguas.
drop function public.submit_contact_solicitation(text, text, text, text, text, text, text)$s0$,
$s0$create function public.submit_contact_solicitation(
  p_profile text, p_origin text, p_name text, p_email text, p_phone text, p_organization text default null,
  p_website text default null, p_subject text default null, p_city text default null, p_state text default null,
  p_job_title text default null, p_employee_range text default null, p_specialty text default null,
  p_service_mode text default null, p_plan_interest text default null
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_org text := nullif(btrim(coalesce(p_organization, '')), '');
  v_subject text := coalesce(nullif(btrim(coalesce(p_subject, '')), ''), 'contact');
  v_city text := nullif(btrim(coalesce(p_city, '')), '');
  v_state text := nullif(upper(btrim(coalesce(p_state, ''))), '');
  v_job text := nullif(btrim(coalesce(p_job_title, '')), '');
  v_range text := nullif(btrim(coalesce(p_employee_range, '')), '');
  v_spec text := nullif(btrim(coalesce(p_specialty, '')), '');
  v_mode text := nullif(btrim(coalesce(p_service_mode, '')), '');
  v_plan text := nullif(btrim(coalesce(p_plan_interest, '')), '');
begin
  -- Honeypot: mesma resposta de sucesso para não alimentar automações.
  if nullif(btrim(coalesce(p_website, '')), '') is not null then return; end if;
  if p_profile not in ('worker', 'company', 'partner', 'sponsor')
     or p_origin not in ('worker', 'company', 'partner', 'intelligence', 'sponsor')
     or (p_origin = 'intelligence' and p_profile <> 'company')
     or (p_origin <> 'intelligence' and p_origin <> p_profile)
     or char_length(v_name) not between 2 and 120
     or char_length(v_email) not between 5 and 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or v_phone !~ '^[0-9]{10,11}$'
     or (v_org is not null and char_length(v_org) not between 2 and 120)
     or v_subject not in ('contact', 'report_request', 'proposal_request', 'specialists_hub', 'continuous_management')
     or (v_city is not null and char_length(v_city) not between 2 and 80)
     or (v_state is not null and v_state not in ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'))
     or (v_job is not null and char_length(v_job) not between 2 and 80)
     or (v_range is not null and v_range not in ('1-9', '10-49', '50-99', '100-499', '500+'))
     or (v_spec is not null and char_length(v_spec) not between 2 and 80)
     or (v_mode is not null and v_mode not in ('in_person', 'remote', 'both'))
     or (v_plan is not null and v_plan not in ('partner-presence', 'partner-highlight'))
     or (p_profile <> 'company' and (v_job is not null or v_range is not null))
     or (p_profile <> 'partner' and (v_spec is not null or v_mode is not null or v_plan is not null))
     or (p_profile not in ('company', 'partner') and (v_city is not null or v_state is not null))
  then raise exception 'dados de contato inválidos' using errcode = '22023'; end if;

  -- Uma solicitação por endereço em 15 minutos; não revela se o e-mail já consta.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_email, 0));
  if exists (select 1 from public.contact_solicitations where email = v_email and created_at > now() - interval '15 minutes') then return; end if;
  insert into public.contact_solicitations (profile, landing_origin, full_name, email, phone, organization_name, subject,
                                            city, state, job_title, employee_range, specialty, service_mode, plan_interest)
  values (p_profile, p_origin, v_name, v_email, v_phone, v_org, v_subject,
          v_city, v_state, v_job, v_range, v_spec, v_mode, v_plan);
end;
$$$s0$,
$s0$revoke all on function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text) from public$s0$,
$s0$grant execute on function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text) to anon, authenticated$s0$,
$s0$-- Lista da Operação com os campos novos (o retorno muda: drop e create).
drop function public.list_contact_solicitations(text, text)$s0$,
$s0$create function public.list_contact_solicitations(p_status text default null, p_profile text default null)
returns table (id uuid, profile text, landing_origin text, full_name text, email text, phone text,
  organization_name text, status text, created_at timestamptz, contacted_at timestamptz, subject text, city text,
  state text, job_title text, employee_range text, specialty text, service_mode text, plan_interest text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_status is not null and p_status not in ('waiting_contact', 'contacted') then raise exception 'filtro inválido' using errcode = '22023'; end if;
  if p_profile is not null and p_profile not in ('worker', 'company', 'partner', 'sponsor') then raise exception 'filtro inválido' using errcode = '22023'; end if;
  return query
    select c.id, c.profile, c.landing_origin, c.full_name, c.email, c.phone, c.organization_name,
      c.status, c.created_at, c.contacted_at, c.subject, c.city, c.state, c.job_title, c.employee_range,
      c.specialty, c.service_mode, c.plan_interest
    from public.contact_solicitations c
    where (p_status is null or c.status = p_status) and (p_profile is null or c.profile = p_profile)
    order by c.created_at desc limit 200;
end;
$$$s0$,
$s0$revoke all on function public.list_contact_solicitations(text, text) from public, anon$s0$,
$s0$grant execute on function public.list_contact_solicitations(text, text) to authenticated$s0$
]::text[]);

commit;
