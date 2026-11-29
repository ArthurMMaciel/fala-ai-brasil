-- GERADO por supabase/tests/tx/build.mjs. Não editar: editar lote7_checks.sql e as migrations.
-- Migrations: 20261129120000_formulario_contato_campos.sql, 20261129130000_planos_parceiro.sql
-- Execução em produção só com liberação escrita do responsável: npx supabase db query --linked < este_arquivo
-- Nada é gravado: subtransação sem COMMIT possível e exceção final. Única sobra: sequências avançadas.
do $tx$
declare
  res jsonb := '{}'::jsonb;
  falhas jsonb := '[]'::jsonb;
  addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_p text := '98765004987687'; cnpj_s text := '98765009987600'; u_p uuid := 'f0000000-0000-0000-0000-000000000051'; u_s uuid := 'f0000000-0000-0000-0000-000000000052'; u_x uuid := 'f0000000-0000-0000-0000-000000000053'; u_op uuid := 'f0000000-0000-0000-0000-000000000054'; v_partner uuid; n int; r record; t timestamptz;
begin
  begin  -- trava: nada pode commitar daqui para dentro
    -- Sem lock em 3 s, falha limpa em vez de enfileirar o site atrás do DDL. (statement_timeout não se aplica: o
    -- cronômetro começa no DO, que é a instrução de topo; um SET aqui dentro não o rearma.)
    execute 'set local lock_timeout = ''3s''';

    -- 20261129120000_formulario_contato_campos.sql (10 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129120000') then
      res := res || jsonb_build_object('20261129120000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Formulário de contato com campos por perfil (decisão do responsável de 2026-11-29, modelo aprovado na sessão do Back).
-- Empresa: cidade/UF, cargo de quem pede e faixa de colaboradores (opcional). Parceiro: área de especialização,
-- cidade/UF, modalidade (presencial, remoto, ambos) e plano de interesse (Presença ou Destaque no Hub). Todos: assunto
-- (contato, pedido de relatório, pedido de proposta, hub de especialistas, gestão continuada).
-- Os campos novos são opcionais no banco e validados quando vierem: o front em produção continua funcionando até o
-- push do Front, que os torna obrigatórios na tela. Armadilha antispam e 1 pedido por e-mail a cada 15 min mantidos.
-- Rollback: supabase/tests/rollback/20261129120000_rollback.sql.

set local lock_timeout = '5s'$s0$;
      execute $s0$alter table public.contact_solicitations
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
    and (profile in ('company', 'partner') or (city is null and state is null)))$s0$;
      execute $s0$-- A assinatura muda (parâmetros novos, todos com padrão): drop e create, para não haver duas versões ambíguas.
drop function public.submit_contact_solicitation(text, text, text, text, text, text, text)$s0$;
      execute $s0$create function public.submit_contact_solicitation(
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
$$$s0$;
      execute $s0$revoke all on function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text) from public$s0$;
      execute $s0$grant execute on function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text) to anon, authenticated$s0$;
      execute $s0$-- Lista da Operação com os campos novos (o retorno muda: drop e create).
drop function public.list_contact_solicitations(text, text)$s0$;
      execute $s0$create function public.list_contact_solicitations(p_status text default null, p_profile text default null)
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
$$$s0$;
      execute $s0$revoke all on function public.list_contact_solicitations(text, text) from public, anon$s0$;
      execute $s0$grant execute on function public.list_contact_solicitations(text, text) to authenticated$s0$;
      res := res || jsonb_build_object('20261129120000', 'aplicada na transação de teste');
    end if;

    -- 20261129130000_planos_parceiro.sql (9 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129130000') then
      res := res || jsonb_build_object('20261129130000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Planos de parceiro: de 3 para 2 (decisão do responsável de 2026-11-29, mapeamento aprovado na sessão do Back).
--   Presença no Hub (partner-presence): R$ 65,00/mês, mesmos direitos de hoje.
--   Destaque no Hub (partner-highlight, novo): R$ 99,00/mês, com o que Profissional e Nacional liberam hoje (conteúdo
--   no perfil e destaque no diretório).
--   Profissional e Nacional: inativos (plans.active = false), sem apagar; não podem ser escolhidos em cadastro novo.
--   Assinaturas existentes nesses dois planos passam para Destaque, mantendo situação e datas.
--   Trial do parceiro: 90 dias no plano escolhido (era um mês). Patrocinador não muda.
-- Rollback: supabase/tests/rollback/20261129130000_rollback.sql.

set local lock_timeout = '5s'$s0$;
      execute $s0$alter table public.plans add column active boolean not null default true$s0$;
      execute $s0$update public.plans set name = 'Presença no Hub', monthly_cents = 6500 where id = 'partner-presence'$s0$;
      execute $s0$insert into public.plans (id, audience, name, monthly_cents) values ('partner-highlight', 'partner', 'Destaque no Hub', 9900)$s0$;
      execute $s0$update public.plans set active = false where id in ('partner-professional', 'partner-national')$s0$;
      execute $s0$update public.subscriptions set plan_id = 'partner-highlight' where plan_id in ('partner-professional', 'partner-national')$s0$;
      execute $s0$create or replace function private.create_subscription(p_audience public.plan_audience, p jsonb, p_company uuid, p_partner uuid, p_sponsor uuid)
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
$$$s0$;
      execute $s0$-- Destaque herda os direitos de Profissional e Nacional (os códigos antigos ficam na lista por segurança, sem uso).
create or replace function public.partner_has_content_plan(p_partner uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions s
                 where s.partner_id = p_partner and s.plan_id in ('partner-highlight', 'partner-professional', 'partner-national')
                   and s.status in ('trialing', 'pending', 'active'));
$$$s0$;
      execute $s0$create or replace function public.list_partner_directory()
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
$$$s0$;
      res := res || jsonb_build_object('20261129130000', 'aplicada na transação de teste');
    end if;

    -- Verificações (lote7_checks.sql)
    -- declare: addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_p text := '98765004987687'; cnpj_s text := '98765009987600'; u_p uuid := 'f0000000-0000-0000-0000-000000000051'; u_s uuid := 'f0000000-0000-0000-0000-000000000052'; u_x uuid := 'f0000000-0000-0000-0000-000000000053'; u_op uuid := 'f0000000-0000-0000-0000-000000000054'; v_partner uuid; n int; r record; t timestamptz;
    -- Verificações de 20261129120000 (campos do formulário de contato) e 20261129130000 (planos de parceiro).
    -- E-mails de teste .invalid; CNPJs de teste conferidos como inexistentes (404 em 2026-11-18). Tudo desfeito no fim.
    if exists (select 1 from public.contact_solicitations where email like 'tx-l7-%@teste.invalid')
       or exists (select 1 from public.partners where document = cnpj_p) or exists (select 1 from public.sponsors where cnpj = cnpj_s) then
      raise exception 'Valor de teste já existe; troque os e-mails/CNPJs do teste.';
    end if;
    
    -- ===== Formulário de contato
    execute 'set local role anon';
    -- Chamada antiga (7 argumentos, como o front em produção): continua aceita, assunto padrão 'contact'.
    perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx Antigo', p_email => 'tx-l7-a@teste.invalid',
      p_phone => '11999990000', p_organization => 'Tx Org', p_website => null);
    -- Empresa com os campos novos.
    perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx Empresa', p_email => 'tx-l7-b@teste.invalid',
      p_phone => '11999990001', p_organization => 'Tx Org', p_subject => 'report_request', p_city => 'Santos', p_state => 'sp',
      p_job_title => 'Gerente de RH', p_employee_range => '50-99');
    -- Parceiro com os campos novos.
    perform public.submit_contact_solicitation(p_profile => 'partner', p_origin => 'partner', p_name => 'Tx Parceiro', p_email => 'tx-l7-c@teste.invalid',
      p_phone => '11999990002', p_subject => 'proposal_request', p_city => 'Recife', p_state => 'PE', p_specialty => 'Psicologia organizacional',
      p_service_mode => 'both', p_plan_interest => 'partner-highlight');
    -- Assuntos acrescentados pelo responsável em 2026-11-29.
    perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx Hub', p_email => 'tx-l7-l@teste.invalid',
      p_phone => '11999990013', p_subject => 'specialists_hub');
    perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx Gestao', p_email => 'tx-l7-m@teste.invalid',
      p_phone => '11999990014', p_subject => 'continuous_management');
    -- Armadilha: sucesso aparente, nada gravado.
    perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx Robo', p_email => 'tx-l7-d@teste.invalid',
      p_phone => '11999990003', p_website => 'http://spam.invalid');
    -- Recusas.
    begin perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx', p_email => 'tx-l7-e@teste.invalid', p_phone => '11999990004', p_specialty => 'X Y');
      falhas := falhas || jsonb_build_object('empresa com campo de parceiro aceita', true); exception when others then null; end;
    begin perform public.submit_contact_solicitation(p_profile => 'partner', p_origin => 'partner', p_name => 'Tx', p_email => 'tx-l7-f@teste.invalid', p_phone => '11999990005', p_employee_range => '1-9');
      falhas := falhas || jsonb_build_object('parceiro com faixa de colaboradores aceito', true); exception when others then null; end;
    begin perform public.submit_contact_solicitation(p_profile => 'worker', p_origin => 'worker', p_name => 'Tx', p_email => 'tx-l7-g@teste.invalid', p_phone => '11999990006', p_city => 'Santos');
      falhas := falhas || jsonb_build_object('trabalhador com cidade aceito', true); exception when others then null; end;
    begin perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx', p_email => 'tx-l7-h@teste.invalid', p_phone => '11999990007', p_state => 'XX');
      falhas := falhas || jsonb_build_object('UF inválida aceita', true); exception when others then null; end;
    begin perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx', p_email => 'tx-l7-i@teste.invalid', p_phone => '11999990008', p_employee_range => '42');
      falhas := falhas || jsonb_build_object('faixa inválida aceita', true); exception when others then null; end;
    begin perform public.submit_contact_solicitation(p_profile => 'company', p_origin => 'company', p_name => 'Tx', p_email => 'tx-l7-j@teste.invalid', p_phone => '11999990009', p_subject => 'outro');
      falhas := falhas || jsonb_build_object('assunto inválido aceito', true); exception when others then null; end;
    begin perform public.submit_contact_solicitation(p_profile => 'partner', p_origin => 'partner', p_name => 'Tx', p_email => 'tx-l7-k@teste.invalid', p_phone => '11999990010', p_plan_interest => 'partner-national');
      falhas := falhas || jsonb_build_object('plano inativo como interesse aceito', true); exception when others then null; end;
    execute 'reset role';
    if (select subject from public.contact_solicitations where email = 'tx-l7-a@teste.invalid') is distinct from 'contact' then
      falhas := falhas || jsonb_build_object('chamada antiga sem assunto padrão', true); end if;
    select * into r from public.contact_solicitations where email = 'tx-l7-b@teste.invalid';
    if r.subject is distinct from 'report_request' or r.state is distinct from 'SP' or r.job_title is distinct from 'Gerente de RH' or r.employee_range is distinct from '50-99' then
      falhas := falhas || jsonb_build_object('campos da empresa não gravados', true); end if;
    select * into r from public.contact_solicitations where email = 'tx-l7-c@teste.invalid';
    if r.service_mode is distinct from 'both' or r.plan_interest is distinct from 'partner-highlight' or r.specialty is null then
      falhas := falhas || jsonb_build_object('campos do parceiro não gravados', true); end if;
    if (select count(*) from public.contact_solicitations where email in ('tx-l7-l@teste.invalid', 'tx-l7-m@teste.invalid')) <> 2 then
      falhas := falhas || jsonb_build_object('assuntos hub e gestão não gravados', true); end if;
    if exists (select 1 from public.contact_solicitations where email = 'tx-l7-d@teste.invalid') then
      falhas := falhas || jsonb_build_object('armadilha gravou', true); end if;
    -- Lista da Operação: com campos novos, só para a equipe.
    insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
    ('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-l7op@teste.invalid', '{}', now(), now());
    insert into private.platform_admins (user_id) values (u_op);
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
    select count(*) into n from public.list_contact_solicitations('waiting_contact', 'partner') l where l.email = 'tx-l7-c@teste.invalid' and l.plan_interest = 'partner-highlight';
    if n <> 1 then falhas := falhas || jsonb_build_object('lista da Operação sem os campos novos', true); end if;
    perform set_config('request.jwt.claims', json_build_object('sub', u_x, 'role', 'authenticated')::text, true);
    begin perform public.list_contact_solicitations(); falhas := falhas || jsonb_build_object('não admin lê a lista', true);
    exception when insufficient_privilege then null; end;
    execute 'reset role';
    
    -- ===== Planos de parceiro
    if (select monthly_cents || '/' || name || '/' || active from public.plans where id = 'partner-presence') is distinct from '6500/Presença no Hub/true'
       or (select monthly_cents || '/' || name || '/' || active from public.plans where id = 'partner-highlight') is distinct from '9900/Destaque no Hub/true'
       or exists (select 1 from public.plans where id in ('partner-professional', 'partner-national') and active)
       or (select count(*) from public.plans where id in ('partner-professional', 'partner-national')) <> 2 then
      falhas := falhas || jsonb_build_object('catálogo de planos de parceiro errado', true);
    end if;
    if exists (select 1 from public.subscriptions where plan_id in ('partner-professional', 'partner-national')) then
      falhas := falhas || jsonb_build_object('assinatura ficou em plano inativo', true); end if;
    -- Cadastro de parceiro em Destaque com trial: 90 dias.
    insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
    ('00000000-0000-0000-0000-000000000000', u_p, 'authenticated', 'authenticated', 'tx-l7p@teste.invalid',
     jsonb_build_object('signup_type', 'partner', 'signup', jsonb_build_object('display_name', 'Tx Parceiro Destaque', 'document_type', 'cnpj', 'document', cnpj_p,
       'specialty', 'Psicologia', 'contact_email', 'tx-l7p-contato@teste.invalid', 'contact_phone', '11999990011',
       'plan_id', 'partner-highlight', 'subscription_mode', 'trial', 'address', addr)), now(), now());
    select id into v_partner from public.partners where user_id = u_p;
    select next_billing_at into t from public.subscriptions where partner_id = v_partner;
    if t is null or t not between now() + interval '89 days' and now() + interval '91 days' then
      falhas := falhas || jsonb_build_object('trial do parceiro diferente de 90 dias', t); end if;
    if not public.partner_has_content_plan(v_partner) then falhas := falhas || jsonb_build_object('Destaque sem conteúdo no perfil', true); end if;
    -- Plano inativo recusado no cadastro.
    begin
      insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
      ('00000000-0000-0000-0000-000000000000', u_x, 'authenticated', 'authenticated', 'tx-l7x@teste.invalid',
       jsonb_build_object('signup_type', 'partner', 'signup', jsonb_build_object('display_name', 'Tx Parceiro Nacional', 'document_type', 'cnpj', 'document', cnpj_s,
         'specialty', 'Psicologia', 'contact_email', 'tx-l7x-contato@teste.invalid', 'contact_phone', '11999990012',
         'plan_id', 'partner-national', 'subscription_mode', 'trial', 'address', addr)), now(), now());
      falhas := falhas || jsonb_build_object('plano inativo aceito no cadastro', true);
    exception when others then null; end;
    -- Patrocinador continua com trial de um mês.
    insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
    ('00000000-0000-0000-0000-000000000000', u_s, 'authenticated', 'authenticated', 'tx-l7s@teste.invalid',
     jsonb_build_object('signup_type', 'sponsor', 'signup', jsonb_build_object('name', 'Tx Patrocinio', 'cnpj', cnpj_s,
       'plan_id', 'sponsor-content', 'subscription_mode', 'trial', 'address', addr)), now(), now());
    select s.next_billing_at into t from public.subscriptions s join public.sponsors sp on sp.id = s.sponsor_id where sp.user_id = u_s;
    if t is null or t > now() + interval '32 days' then falhas := falhas || jsonb_build_object('trial do patrocinador mudou', t); end if;
    res := res || jsonb_build_object('verificações do lote 7', 'executadas');
    

    execute 'reset role';
    res := res || jsonb_build_object('falhas', falhas, 'aprovado', jsonb_array_length(falhas) = 0);
    raise exception 'RESULTADOS %', res;
  exception when others then
    if sqlerrm like 'RESULTADOS %' then raise; end if;
    raise exception 'ABORTADO (nada gravado): % [%]', sqlerrm, sqlstate;
  end;
end $tx$;
