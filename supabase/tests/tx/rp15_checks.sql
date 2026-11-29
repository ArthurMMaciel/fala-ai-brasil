-- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000041'; u_c uuid := 'f0000000-0000-0000-0000-000000000042'; u_op uuid := 'f0000000-0000-0000-0000-000000000043'; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_c text := '16180339000157'; v_co uuid; base jsonb; ok_r jsonb; meta jsonb; cp uuid[] := '{}'; jb uuid[] := '{}'; v_out text; outs text[] := '{}'; i int; v_m text[]; mine uuid[] := '{}';
-- Verificações de 20261129210000 (tabela RP interna de 15 códigos ligada ao Guia MTE 2025; ADR-0029, revisão de
-- 2026-11-29). Tudo é desfeito no fim (exceção RESULTADOS). A OpenAI NÃO é chamada: resultados escritos à mão.
if exists (select 1 from public.companies where cnpj = cnpj_c) or exists (select 1 from public.workers where cpf = '27182818205') then
  raise exception 'Valor de teste já existe; troque o CNPJ/CPF do teste.';
end if;

-- 1) Tabelas: 15 códigos, 13 fatores do MTE, 18 ligações, subcarga sem código.
if (select count(*) from public.rp_factors) <> 15 or (select string_agg(code, ',' order by position) from public.rp_factors)
   <> 'RP01,RP02,RP03,RP04,RP05,RP06,RP07,RP08,RP09,RP10,RP11,RP12,RP13,RP14,RP15' then
  falhas := falhas || jsonb_build_object('15 códigos internos', (select string_agg(code, ',' order by position) from public.rp_factors));
end if;
if (select name from public.rp_factors where code = 'RP08') is distinct from 'Falta de clareza de papéis e responsabilidades' then
  falhas := falhas || jsonb_build_object('nome do RP08', true);
end if;
if (select count(*) from public.mte_factors) <> 13
   or (select name from public.mte_factors where position = 10) is distinct from 'Excesso de demandas no trabalho (sobrecarga)'
   or exists (select 1 from public.mte_factors where source_page <> 7 or guide_version <> 'mte-2025') then
  falhas := falhas || jsonb_build_object('fatores do MTE', true);
end if;
if (select count(*) from public.rp_factor_mte) <> 18 or exists (select 1 from public.rp_factor_mte where mte_position = 9)
   or exists (select 1 from public.rp_factors r where not exists (select 1 from public.rp_factor_mte l where l.rp_code = r.code)) then
  falhas := falhas || jsonb_build_object('ligação ao MTE', true);
end if;
res := res || jsonb_build_object('classificacoes_antes', (select count(*) from public.complaint_ai_classifications));

-- 2) Cenário: equipe, empresa verificada, chave em 'on'.
base := jsonb_build_object('category', 'Carga de trabalho', 'title', 'Tx RP15', 'original_content', 'Tx relato: metas impossíveis.',
                           'shared_content', 'Tx relato: metas impossíveis.');
ok_r := jsonb_build_object(
  'fatores', jsonb_build_array(jsonb_build_object('codigo', 'RP03', 'situacao_relatada', 'O relato descreve metas acima do possível.',
                                                  'verificar', 'Verificar a definição das metas da equipe.')),
  'prioridade', 'media', 'risco_alto', jsonb_build_object('sim', false, 'motivo', '', 'categorias', '[]'::jsonb),
  'confianca', 0.9, 'fora_de_escopo', false);
meta := jsonb_build_object('model_requested', 'gpt-4.1', 'model_returned', 'gpt-4.1-2025-04-14', 'prompt_version', 'rp-2026-11-29.2',
  'prompt_sha256', repeat('b', 64), 'local_flags', '[]'::jsonb, 'input_tokens', 1900, 'cached_input_tokens', 0, 'output_tokens', 300, 'latency_ms', 2000);

insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-rp15-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx RP15 Trabalhador', 'cpf', '27182818205', 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-rp15-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx RP15 Empresa Ltda', 'cnpj', cnpj_c, 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-rp15-op@teste.invalid', '{}', now(), now());
insert into private.platform_admins (user_id) values (u_op);
select company_id into v_co from public.company_users where user_id = u_c;

execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_verify_representative(v_co, u_c, 'verified', 'callback', 'Tx ligação ao telefone do site', null);
perform public.ops_set_ai_automation('on', 'Tx ligar para testar a tabela RP de 15 códigos.');
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
for i in 1..8 loop
  cp := cp || public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
end loop;
perform public.set_complaint_immediate_risk(x, false) from unnest(cp) x;
execute 'reset role';
mine := cp;
for i in 1..8 loop
  jb := jb || (select id from private.ai_jobs where complaint_id = cp[i]);
end loop;
execute 'set local role service_role';
perform public.ai_claim(20);

-- 3) Desfechos. 1: RP03 sai. 2: RP08 (agora falta de clareza) sai. 3: RP01 sozinho sai (decisão de 2026-11-29).
-- 4: evento_traumatico retém. 5: categoria com "sim" = false retém. 6: 16 fatores = erro. 7: código antigo
-- inexistente (RP16) = invalid_factor. 8: RP14 + RP15 saem.
outs := outs || public.ai_apply_complaint(jb[1], ok_r, meta);
outs := outs || public.ai_apply_complaint(jb[2], ok_r || jsonb_build_object('fatores', jsonb_build_array(
  jsonb_build_object('codigo', 'RP08', 'situacao_relatada', 'O relato descreve tarefas sem responsável definido.', 'verificar', 'Verificar a definição de papéis.'))), meta);
outs := outs || public.ai_apply_complaint(jb[3], ok_r || jsonb_build_object('fatores', jsonb_build_array(
  jsonb_build_object('codigo', 'RP01', 'situacao_relatada', 'O relato descreve humilhações frequentes em reuniões.', 'verificar', 'Verificar a conduta nas reuniões.'))), meta);
outs := outs || public.ai_apply_complaint(jb[4], ok_r || jsonb_build_object('risco_alto', jsonb_build_object('sim', true,
  'motivo', 'Relato de acidente grave presenciado no trabalho.', 'categorias', jsonb_build_array('evento_traumatico'))), meta);
outs := outs || public.ai_apply_complaint(jb[5], ok_r || jsonb_build_object('risco_alto', jsonb_build_object('sim', false,
  'motivo', '', 'categorias', jsonb_build_array('violencia'))), meta);
outs := outs || public.ai_apply_complaint(jb[6], ok_r || jsonb_build_object('fatores',
  (select jsonb_agg(jsonb_build_object('codigo', 'RP03', 'situacao_relatada', 'x', 'verificar', 'y')) from generate_series(1, 16))), meta);
outs := outs || public.ai_apply_complaint(jb[7], ok_r || jsonb_build_object('fatores', jsonb_build_array(
  jsonb_build_object('codigo', 'RP03', 'situacao_relatada', 'x', 'verificar', 'y'),
  jsonb_build_object('codigo', 'RP16', 'situacao_relatada', 'x', 'verificar', 'y'))), meta);
outs := outs || public.ai_apply_complaint(jb[8], ok_r || jsonb_build_object('fatores', jsonb_build_array(
  jsonb_build_object('codigo', 'RP14', 'situacao_relatada', 'O relato descreve mudança de setor sem aviso.', 'verificar', 'Verificar como a mudança foi comunicada.'),
  jsonb_build_object('codigo', 'RP15', 'situacao_relatada', 'O relato descreve informações contraditórias da gestão.', 'verificar', 'Verificar os canais de comunicação.'))), meta);
execute 'reset role';
res := res || jsonb_build_object('desfechos', to_jsonb(outs));
if outs is distinct from array['released', 'released', 'released', 'kept_high_risk', 'kept_high_risk', 'error', 'kept_low_confidence', 'released'] then
  falhas := falhas || jsonb_build_object('desfechos', to_jsonb(outs));
end if;
if not exists (select 1 from public.ai_decisions where complaint_id = cp[4] and high_risk and risk_categories = '{evento_traumatico}')
   or not exists (select 1 from public.ai_decisions where complaint_id = cp[5] and high_risk and risk_categories = '{violencia}')
   or not exists (select 1 from public.ai_decisions where complaint_id = cp[7] and 'invalid_factor' = any (local_flags) and factor_codes = '{RP03}')
   or not exists (select 1 from public.ai_decisions where complaint_id = cp[1] and prompt_version = 'rp-2026-11-29.2' and factor_codes = '{RP03}') then
  falhas := falhas || jsonb_build_object('auditoria dos desfechos', true);
end if;
if exists (select 1 from public.complaints where id in (cp[4], cp[5], cp[6], cp[7]) and status <> 'in_review') then
  falhas := falhas || jsonb_build_object('caso retido saiu da revisão', true);
end if;

-- 4) Empresa: fatores com os nomes do MTE ligados, 'equivalente' antes de 'parcial'; caso retido não aparece.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
select f.mte_factors into v_m from public.get_complaint_rp_factors(cp[1]) f where f.code = 'RP03';
if v_m is distinct from array['Excesso de demandas no trabalho (sobrecarga)'] then
  falhas := falhas || jsonb_build_object('MTE do RP03', to_jsonb(v_m));
end if;
select f.mte_factors into v_m from public.get_complaint_rp_factors(cp[3]) f where f.code = 'RP01';
if v_m is distinct from array['Assédio de qualquer natureza no trabalho', 'Eventos violentos ou traumáticos'] then
  falhas := falhas || jsonb_build_object('MTE do RP01', to_jsonb(v_m));
end if;
if (select string_agg(code, ',' order by code) from public.get_complaint_rp_factors(cp[8])) is distinct from 'RP14,RP15' then
  falhas := falhas || jsonb_build_object('fatores de 8', true);
end if;
if exists (select 1 from public.get_complaint_rp_factors(cp[4])) then falhas := falhas || jsonb_build_object('empresa viu caso retido', true); end if;
if (select count(*) from public.rp_factor_mte) <> 18 or (select count(*) from public.mte_factors) <> 13 then
  falhas := falhas || jsonb_build_object('empresa não lê as tabelas de referência', true);
end if;
execute 'reset role';
execute 'set local role anon';
begin
  perform 1 from public.rp_factor_mte limit 1;
  falhas := falhas || jsonb_build_object('anon leu rp_factor_mte', true);
exception when insufficient_privilege then null; end;
begin
  perform public.get_complaint_rp_factors(cp[1]);
  falhas := falhas || jsonb_build_object('anon chamou get_complaint_rp_factors', true);
exception when insufficient_privilege then null; end;
execute 'reset role';

-- 5) Equipe vê os nomes novos na triagem.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
if not exists (select 1 from public.ops_ai_triage(cp[2]) t, jsonb_array_elements(t.factors) f
               where f ->> 'name' = 'Falta de clareza de papéis e responsabilidades') then
  falhas := falhas || jsonb_build_object('triagem da equipe sem o nome novo do RP08', true);
end if;
perform public.ops_set_ai_automation('off', 'Tx desligar depois do teste da tabela RP.');
execute 'reset role';
res := res || jsonb_build_object('casos_do_teste', cardinality(mine));
