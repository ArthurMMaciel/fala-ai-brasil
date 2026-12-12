-- GERADO por supabase/tests/tx/build.mjs. Não editar: editar precos_parceiro_checks.sql e as migrations.
-- Migrations: 20261212120000_precos_parceiro_dezembro.sql
-- Execução em produção só com liberação escrita do responsável: npx supabase db query --linked < este_arquivo
-- Nada é gravado: subtransação sem COMMIT possível e exceção final. Única sobra: sequências avançadas.
do $tx$
declare
  res jsonb := '{}'::jsonb;
  falhas jsonb := '[]'::jsonb;
  addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_p text := '98765004987687'; cnpj_s text := '98765009987600'; u_p uuid := 'f0000000-0000-0000-0000-000000000061'; u_s uuid := 'f0000000-0000-0000-0000-000000000062'; v_partner uuid; t timestamptz; n_antes int; n_depois int;
begin
  begin  -- trava: nada pode commitar daqui para dentro
    -- Sem lock em 3 s, falha limpa em vez de enfileirar o site atrás do DDL. (statement_timeout não se aplica: o
    -- cronômetro começa no DO, que é a instrução de topo; um SET aqui dentro não o rearma.)
    execute 'set local lock_timeout = ''3s''';

    -- 20261212120000_precos_parceiro_dezembro.sql (4 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261212120000') then
      res := res || jsonb_build_object('20261212120000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Preços e trial do parceiro iguais aos da página Parceiros (TASK-0047; página mudada no PR 31, revisão Page RH 02).
--   Presença no Hub (partner-presence): R$ 65,00 -> R$ 109,00/mês.
--   Destaque no Hub (partner-highlight): R$ 99,00 -> R$ 149,00/mês.
--   Trial do parceiro novo: 90 -> 60 dias. Patrocinador e empresa não mudam.
-- Assinaturas que já existem: nenhuma linha de public.subscriptions é tocada. Trials em curso mantêm o next_billing_at
-- já gravado (90 dias). O preço não fica na assinatura: quem já assina passa a ver o valor novo do plano. O pagamento
-- continua simulado (ADR-0005). Decisão do responsável registrada na TASK-0047.
-- Rollback: supabase/tests/rollback/20261212120000_rollback.sql.

set local lock_timeout = '5s'$s0$;
      execute $s0$update public.plans set monthly_cents = 10900 where id = 'partner-presence'$s0$;
      execute $s0$update public.plans set monthly_cents = 14900 where id = 'partner-highlight'$s0$;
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
  -- Trial: 60 dias para parceiro (2026-12-12, TASK-0047; eram 90); um mês de calendário para os demais.
  -- Pagamento continua simulado (ADR-0005). O front usa o mesmo prazo em src/domain/commercial.ts (partnerTrialDays).
  insert into public.subscriptions (company_id, partner_id, sponsor_id, plan_id, mode, status, next_billing_at)
  values (
    p_company, p_partner, p_sponsor, v_plan.id, v_mode,
    case when v_mode = 'trial' then 'trialing'::public.subscription_status else 'pending'::public.subscription_status end,
    case when v_mode = 'trial' then now() + case when p_audience = 'partner' then interval '60 days' else interval '1 month' end end
  );
end;
$$$s0$;
      res := res || jsonb_build_object('20261212120000', 'aplicada na transação de teste');
    end if;

    -- Verificações (precos_parceiro_checks.sql)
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
    

    execute 'reset role';
    res := res || jsonb_build_object('falhas', falhas, 'aprovado', jsonb_array_length(falhas) = 0);
    raise exception 'RESULTADOS %', res;
  exception when others then
    if sqlerrm like 'RESULTADOS %' then raise; end if;
    raise exception 'ABORTADO (nada gravado): % [%]', sqlerrm, sqlstate;
  end;
end $tx$;
