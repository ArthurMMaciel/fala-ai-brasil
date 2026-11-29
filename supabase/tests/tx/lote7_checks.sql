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
