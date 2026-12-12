-- declare: addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_p text := '98765004987687'; cnpj_s text := '98765009987600'; u_p uuid := 'f0000000-0000-0000-0000-000000000061'; u_s uuid := 'f0000000-0000-0000-0000-000000000062'; v_partner uuid; t timestamptz; n_antes int; n_depois int;
-- Verificações de 20261212120000 (preços e trial do parceiro, TASK-0047).
-- E-mails de teste .invalid; CNPJs de teste os mesmos do lote 7 (inexistentes). Tudo desfeito no fim.
if exists (select 1 from public.partners where document = cnpj_p) or exists (select 1 from public.sponsors where cnpj = cnpj_s) then
  raise exception 'Valor de teste já existe; troque os CNPJs do teste.';
end if;

-- Catálogo: valores novos, nomes e situação de antes.
if (select monthly_cents || '/' || name || '/' || active from public.plans where id = 'partner-presence') is distinct from '10900/Presença no Hub/true'
   or (select monthly_cents || '/' || name || '/' || active from public.plans where id = 'partner-highlight') is distinct from '14900/Destaque no Hub/true'
   or exists (select 1 from public.plans where id in ('partner-professional', 'partner-national') and active) then
  falhas := falhas || jsonb_build_object('catálogo de planos de parceiro errado', true);
end if;

-- Função continua security definer com search_path vazio.
if not (select prosecdef and proconfig @> array['search_path=""'] from pg_proc
        where oid = to_regprocedure('private.create_subscription(public.plan_audience,jsonb,uuid,uuid,uuid)')) then
  falhas := falhas || jsonb_build_object('create_subscription perdeu security definer ou search_path', true); end if;

-- Trials já gravados não mudam (a migration não toca public.subscriptions): a contagem de trials de parceiro com
-- vencimento além de 60 dias a partir da criação continua a mesma antes e depois do cadastro de teste.
select count(*) into n_antes from public.subscriptions where partner_id is not null and status = 'trialing'
  and next_billing_at > created_at + interval '61 days';

-- Cadastro de parceiro em Presença com trial: 60 dias.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_p, 'authenticated', 'authenticated', 'tx-pp-p@teste.invalid',
 jsonb_build_object('signup_type', 'partner', 'signup', jsonb_build_object('display_name', 'Tx Parceiro Presença', 'document_type', 'cnpj', 'document', cnpj_p,
   'specialty', 'Psicologia', 'contact_email', 'tx-pp-contato@teste.invalid', 'contact_phone', '11999990021',
   'plan_id', 'partner-presence', 'subscription_mode', 'trial', 'address', addr)), now(), now());
select id into v_partner from public.partners where user_id = u_p;
select next_billing_at into t from public.subscriptions where partner_id = v_partner;
if t is null or t not between now() + interval '59 days' and now() + interval '61 days' then
  falhas := falhas || jsonb_build_object('trial do parceiro diferente de 60 dias', t); end if;

select count(*) into n_depois from public.subscriptions where partner_id is not null and status = 'trialing'
  and next_billing_at > created_at + interval '61 days';
if n_depois <> n_antes then falhas := falhas || jsonb_build_object('trials antigos mudaram', jsonb_build_array(n_antes, n_depois)); end if;

-- Patrocinador continua com trial de um mês.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_s, 'authenticated', 'authenticated', 'tx-pp-s@teste.invalid',
 jsonb_build_object('signup_type', 'sponsor', 'signup', jsonb_build_object('name', 'Tx Patrocinio', 'cnpj', cnpj_s,
   'plan_id', 'sponsor-content', 'subscription_mode', 'trial', 'address', addr)), now(), now());
select s.next_billing_at into t from public.subscriptions s join public.sponsors sp on sp.id = s.sponsor_id where sp.user_id = u_s;
if t is null or t > now() + interval '32 days' then falhas := falhas || jsonb_build_object('trial do patrocinador mudou', t); end if;
res := res || jsonb_build_object('verificações de preços do parceiro', 'executadas', 'trials de parceiro acima de 60 dias', n_antes);
