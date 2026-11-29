-- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000031'; u_c uuid := 'f0000000-0000-0000-0000-000000000032'; u_op uuid := 'f0000000-0000-0000-0000-000000000033'; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_c text := '16180339000157'; v_co uuid; base jsonb; ok_r jsonb; meta jsonb; cp_a uuid; cp_b uuid; cp_c uuid; cp_d uuid; cp_e uuid; cp_f uuid; cp_g uuid; cp_h uuid; cp_i uuid; cp_j uuid; cp_k uuid; j_a uuid; j_b uuid; j_c uuid; j_d uuid; j_e uuid; j_f uuid; j_g uuid; j_h uuid; j_i uuid; j_n uuid; cp_r uuid; cp_n uuid; jobs uuid[]; v_job uuid; v_resp uuid; v_out text; n int; r record; mine uuid[] := '{}';
-- Verificações de 20261129180000 (triagem por IA, ADR-0029). Tudo é desfeito no fim (exceção RESULTADOS).
-- A OpenAI NÃO é chamada: o papel da Edge Function é feito aqui com service_role e resultados escritos à mão.
-- Em produção a chave nasce 'off', então não há trabalho real na fila; as contagens filtram pelos casos do teste.
if exists (select 1 from public.companies where cnpj = cnpj_c) or exists (select 1 from public.workers where cpf = '27182818205') then
  raise exception 'Valor de teste já existe; troque o CNPJ/CPF do teste.';
end if;
base := jsonb_build_object('category', 'Carga de trabalho', 'title', 'Tx IA', 'original_content', 'Tx relato: metas impossíveis e horas extras.',
                           'shared_content', 'Tx relato: metas impossíveis e horas extras.');
ok_r := jsonb_build_object(
  'fatores', jsonb_build_array(jsonb_build_object('codigo', 'RP10', 'situacao_relatada', 'O relato descreve metas que exigem horas extras.',
                                                  'verificar', 'Verificar a distribuição de tarefas e o registro de jornada.')),
  'prioridade', 'media', 'risco_alto', jsonb_build_object('sim', false, 'motivo', '', 'categorias', '[]'::jsonb),
  'confianca', 0.9, 'fora_de_escopo', false);
meta := jsonb_build_object('model_requested', 'gpt-4.1', 'model_returned', 'gpt-4.1-2025-04-14', 'prompt_version', 'rp-2026-11-29.1',
  'prompt_sha256', repeat('a', 64), 'local_flags', '[]'::jsonb, 'input_tokens', 1800, 'cached_input_tokens', 0, 'output_tokens', 300, 'latency_ms', 2100);

insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-ia-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx IA Trabalhador', 'cpf', '27182818205', 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-ia-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx IA Empresa Ltda', 'cnpj', cnpj_c, 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-ia-op@teste.invalid', '{}', now(), now());
insert into private.platform_admins (user_id) values (u_op);
select company_id into v_co from public.company_users where user_id = u_c;

-- 1) Estado inicial: 13 fatores na ordem do guia e chave desligada; desligada, nada entra na fila.
if (select count(*) from public.rp_factors) <> 13 or (select string_agg(code, ',' order by position) from public.rp_factors)
   <> 'RP01,RP02,RP03,RP04,RP05,RP06,RP07,RP08,RP09,RP10,RP11,RP12,RP13' then
  falhas := falhas || jsonb_build_object('fatores RP fora da ordem do guia', true);
end if;
if (select automation from private.ai_settings) <> 'off' then falhas := falhas || jsonb_build_object('chave não nasce off', true); end if;
-- Modo público (landing, sem login): só o texto do modo.
execute 'set local role anon';
if public.ai_automation_mode() is distinct from 'off' then falhas := falhas || jsonb_build_object('modo público anon (esperado off)', public.ai_automation_mode()); end if;
execute 'reset role';
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
cp_k := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
execute 'reset role';
if exists (select 1 from private.ai_jobs where complaint_id = cp_k) then falhas := falhas || jsonb_build_object('fila com chave off', true); end if;

-- 2) Liga pela equipe (com motivo e trilha); conta comum não liga.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
begin
  perform public.ops_set_ai_automation('on', 'Tx tentativa sem papel de equipe.');
  falhas := falhas || jsonb_build_object('trabalhador ligou a IA', true);
exception when insufficient_privilege then null; end;
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_verify_representative(v_co, u_c, 'verified', 'callback', 'Tx ligação ao telefone do site', null);
perform public.ops_set_ai_automation('on', 'Tx ligar a triagem automática no teste.');
if public.ai_automation_mode() is distinct from 'on' then falhas := falhas || jsonb_build_object('modo público depois de ligar', public.ai_automation_mode()); end if;
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
cp_a := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_b := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_c := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_d := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_e := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_f := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_g := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_h := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_i := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
-- O trabalhador responde "não" ao risco imediato (sem isso, nada é classificado).
perform public.set_complaint_immediate_risk(x, false) from unnest(array[cp_a, cp_b, cp_c, cp_d, cp_e, cp_f, cp_g, cp_h, cp_i]) x;
execute 'reset role';
mine := array[cp_a, cp_b, cp_c, cp_d, cp_e, cp_f, cp_g, cp_h, cp_i];
if (select count(*) from private.ai_jobs where complaint_id = any (mine) and status = 'pending') <> 9 then
  falhas := falhas || jsonb_build_object('jobs pendentes (esperado 9)', (select count(*) from private.ai_jobs where complaint_id = any (mine)));
end if;
if (select count(*) from public.ai_automation_log where reason like 'Tx %') <> 1 then
  falhas := falhas || jsonb_build_object('trilha da chave', true);
end if;

-- 3) Interface da função: só service_role; devolve o texto e nada de identidade.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
begin
  perform public.ai_claim(5);
  falhas := falhas || jsonb_build_object('conta autenticada reservou trabalho', true);
exception when insufficient_privilege then null; end;
execute 'reset role';
select array_agg(id) into jobs from private.ai_jobs where complaint_id = any (mine);
execute 'set local role service_role';
for r in select * from public.ai_claim(20) loop
  if r.job_id = any (jobs) and (r.shared_text is distinct from 'Tx relato: metas impossíveis e horas extras.' or r.kind <> 'classify_complaint') then
    falhas := falhas || jsonb_build_object('linha devolvida pelo claim', to_jsonb(r));
  end if;
end loop;
execute 'reset role';
-- Ids dos trabalhos, lidos fora do papel service_role (ele não lê o schema private).
select id into j_a from private.ai_jobs where complaint_id = cp_a;
select id into j_b from private.ai_jobs where complaint_id = cp_b;
select id into j_c from private.ai_jobs where complaint_id = cp_c;
select id into j_d from private.ai_jobs where complaint_id = cp_d;
select id into j_e from private.ai_jobs where complaint_id = cp_e;
select id into j_f from private.ai_jobs where complaint_id = cp_f;
select id into j_g from private.ai_jobs where complaint_id = cp_g;
select id into j_h from private.ai_jobs where complaint_id = cp_h;
select id into j_i from private.ai_jobs where complaint_id = cp_i;
if (select count(*) from private.ai_jobs where complaint_id = any (mine) and status = 'sending') <> 9 then
  falhas := falhas || jsonb_build_object('reserva dos 9', true);
end if;

-- 4) Desfechos da classificação.
execute 'set local role service_role';
v_out := public.ai_apply_complaint(j_a, ok_r, meta);
if v_out <> 'released' then falhas := falhas || jsonb_build_object('A esperado released', v_out); end if;
v_out := public.ai_apply_complaint(j_b, ok_r || jsonb_build_object('risco_alto', jsonb_build_object('sim', true, 'motivo', 'Relato de ameaça à integridade física.', 'categorias', jsonb_build_array('ameaca'))), meta);
if v_out <> 'kept_high_risk' then falhas := falhas || jsonb_build_object('B (risco do modelo) esperado kept_high_risk', v_out); end if;
v_out := public.ai_apply_complaint(j_c, ok_r, meta || jsonb_build_object('local_flags', jsonb_build_array('risk_violencia')));
if v_out <> 'kept_high_risk' then falhas := falhas || jsonb_build_object('C (sinal local) esperado kept_high_risk', v_out); end if;
v_out := public.ai_apply_complaint(j_d, ok_r || jsonb_build_object('fatores', jsonb_build_array(jsonb_build_object('codigo', 'RP08', 'situacao_relatada', 'x', 'verificar', 'y'))), meta);
if v_out <> 'kept_high_risk' then falhas := falhas || jsonb_build_object('D (RP08) esperado kept_high_risk', v_out); end if;
v_out := public.ai_apply_complaint(j_e, ok_r || jsonb_build_object('confianca', 0.5), meta);
if v_out <> 'kept_low_confidence' then falhas := falhas || jsonb_build_object('E esperado kept_low_confidence', v_out); end if;
v_out := public.ai_apply_complaint(j_f, ok_r - 'confianca', meta);
if v_out <> 'error' then falhas := falhas || jsonb_build_object('F (resultado inválido) esperado error', v_out); end if;
perform public.ai_fail(j_g, 'timeout', jsonb_build_object('model_requested', 'gpt-4.1', 'latency_ms', 25000));
v_out := public.ai_apply_complaint(j_i, ok_r, meta || jsonb_build_object('local_flags', jsonb_build_array('pii_email')));
if v_out <> 'kept_flagged' then falhas := falhas || jsonb_build_object('I (e-mail no texto) esperado kept_flagged', v_out); end if;
execute 'reset role';
-- H: a equipe decide entre a reserva e o resultado.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_decide_complaint(cp_h, 'released', null);
execute 'reset role';
execute 'set local role service_role';
v_out := public.ai_apply_complaint(j_h, ok_r, meta);
if v_out <> 'superseded' then falhas := falhas || jsonb_build_object('H esperado superseded', v_out); end if;
-- Resultado repetido para o mesmo trabalho: recusado.
begin
  perform public.ai_apply_complaint(j_a, ok_r, meta);
  falhas := falhas || jsonb_build_object('resultado aplicado duas vezes', true);
exception when others then null; end;
execute 'reset role';

if (select status from public.complaints where id = cp_a) <> 'shared' then falhas := falhas || jsonb_build_object('A não liberada', true); end if;
if exists (select 1 from public.complaints where id in (cp_b, cp_c, cp_d, cp_e, cp_f, cp_g, cp_i) and status <> 'in_review') then
  falhas := falhas || jsonb_build_object('caso retido saiu da revisão', true);
end if;
if not exists (select 1 from public.complaint_reviews where complaint_id = cp_a and reviewer_id is null and decision = 'released')
   or not exists (select 1 from public.complaint_events where complaint_id = cp_a and status = 'shared' and actor = 'platform') then
  falhas := falhas || jsonb_build_object('trilha da liberação automática', true);
end if;
if not exists (select 1 from private.notification_outbox o join public.complaint_events e on o.dedupe_key = 'company_update:' || e.id
               where e.complaint_id = cp_a and o.reason = 'released') then
  falhas := falhas || jsonb_build_object('liberação automática sem aviso à empresa', true);
end if;
if (select count(*) from public.ai_decisions where complaint_id = any (mine)) <> 9 then
  falhas := falhas || jsonb_build_object('decisões auditadas (esperado 9)', (select count(*) from public.ai_decisions where complaint_id = any (mine)));
end if;
if exists (select 1 from public.ai_decisions where complaint_id = cp_a and (model_returned is distinct from 'gpt-4.1-2025-04-14'
           or prompt_version is distinct from 'rp-2026-11-29.1' or factor_codes <> '{RP10}' or input_tokens <> 1800 or outcome <> 'released')) then
  falhas := falhas || jsonb_build_object('auditoria incompleta em A', true);
end if;
if (select outcome || ':' || error_code from public.ai_decisions where complaint_id = cp_g) is distinct from 'error:timeout' then
  falhas := falhas || jsonb_build_object('falha G não auditada', true);
end if;
begin
  update public.ai_decisions set outcome = 'released' where complaint_id = cp_b;
  falhas := falhas || jsonb_build_object('auditoria alterável', true);
exception when others then null; end;

-- 4b) Risco imediato: "sim" não chega à IA e vai ao topo da fila; sem resposta, espera e depois fica com a equipe.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
cp_r := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
cp_n := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
perform public.set_complaint_immediate_risk(cp_r, true);
perform public.set_complaint_immediate_risk(cp_r, true);  -- repetido: aceito sem efeito
begin
  perform public.set_complaint_immediate_risk(cp_r, false);
  falhas := falhas || jsonb_build_object('"sim" virou "não"', true);
exception when others then null; end;
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
begin
  perform public.set_complaint_immediate_risk(cp_n, false);
  falhas := falhas || jsonb_build_object('empresa respondeu o risco do trabalhador', true);
exception when others then null; end;
execute 'reset role';
if (select status from private.ai_jobs where complaint_id = cp_r) <> 'skipped'
   or not exists (select 1 from public.ai_decisions where complaint_id = cp_r and job_id is null and outcome = 'kept_high_risk'
                  and local_flags = '{risk_immediate}')
   or (select count(*) from public.ai_decisions where complaint_id = cp_r) <> 1 then
  falhas := falhas || jsonb_build_object('risco imediato "sim" não retido e auditado', true);
end if;
select id into j_n from private.ai_jobs where complaint_id = cp_n;
execute 'set local role service_role';
if exists (select 1 from public.ai_claim(20) x where x.job_id = j_n) then
  falhas := falhas || jsonb_build_object('caso sem resposta de risco foi reservado', true);
end if;
execute 'reset role';
update private.ai_jobs set created_at = now() - interval '20 minutes' where id = j_n;
execute 'set local role service_role';
perform public.ai_claim(20);
execute 'reset role';
if (select status from private.ai_jobs where id = j_n) <> 'skipped'
   or not exists (select 1 from public.ai_decisions where job_id = j_n and outcome = 'kept_flagged' and local_flags = '{no_risk_answer}')
   or (select status from public.complaints where id = cp_n) <> 'in_review' then
  falhas := falhas || jsonb_build_object('caso sem resposta de risco não ficou com a equipe', true);
end if;
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
if (select q.complaint_id from public.ops_ai_queue() q limit 1) is distinct from cp_r then
  falhas := falhas || jsonb_build_object('risco imediato fora do topo da fila', true);
end if;
execute 'reset role';

-- 5) Empresa vê fatores de A (liberada), sem risco; não vê nada de B (em revisão) nem lê as tabelas.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
if (select string_agg(code, ',') from public.get_complaint_rp_factors(cp_a)) is distinct from 'RP10' then
  falhas := falhas || jsonb_build_object('empresa sem fatores de A', true);
end if;
if exists (select 1 from public.get_complaint_rp_factors(cp_b)) then falhas := falhas || jsonb_build_object('empresa viu fatores de caso retido', true); end if;
begin
  perform 1 from public.ai_decisions limit 1;
  falhas := falhas || jsonb_build_object('empresa leu ai_decisions', true);
exception when insufficient_privilege then null; end;
begin
  perform 1 from public.complaint_ai_classifications limit 1;
  falhas := falhas || jsonb_build_object('empresa leu classificações', true);
exception when insufficient_privilege then null; end;

-- 6) Resposta da empresa: adequada sai sozinha; reprovada fica em revisão (nada volta à empresa).
perform public.respond_complaint(cp_a, 'Tx vamos revisar as metas e a jornada da equipe neste mês.');
execute 'reset role';
select id into v_resp from public.company_responses where complaint_id = cp_a and review_status = 'in_review';
select id into v_job from private.ai_jobs where response_id = v_resp;
execute 'set local role service_role';
perform public.ai_claim(20);
v_out := public.ai_apply_response(v_job, jsonb_build_object('adequada', true, 'problemas', '[]'::jsonb,
  'descricao_para_trabalhador', 'A empresa informou que vai revisar as metas e a jornada da equipe neste mês.', 'confianca', 0.9), meta);
execute 'reset role';
if v_out <> 'released' or (select review_status || ':' || summary_source from public.company_responses where id = v_resp) <> 'released:ai'
   or (select status from public.complaints where id = cp_a) <> 'answered' then
  falhas := falhas || jsonb_build_object('resposta adequada não liberada', v_out);
end if;
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
perform public.respond_complaint(cp_a, 'Tx quem fez esse relato precisa vir conversar com o gerente.');
execute 'reset role';
select id into v_resp from public.company_responses where complaint_id = cp_a and review_status = 'in_review';
select id into v_job from private.ai_jobs where response_id = v_resp;
execute 'set local role service_role';
perform public.ai_claim(20);
v_out := public.ai_apply_response(v_job, jsonb_build_object('adequada', false, 'problemas', jsonb_build_array('tentativa_de_identificar'),
  'descricao_para_trabalhador', 'A empresa pediu que a pessoa se apresente.', 'confianca', 0.95), meta);
execute 'reset role';
if v_out <> 'kept_flagged' or (select review_status from public.company_responses where id = v_resp) <> 'in_review'
   or (select status from public.complaints where id = cp_a) <> 'answer_in_review'
   or exists (select 1 from public.company_response_reviews where response_id = v_resp) then
  falhas := falhas || jsonb_build_object('resposta reprovada não ficou em revisão humana', v_out);
end if;
-- Resposta adequada mas com sinal local: fica.
-- Caso B (risco alto) liberado pela equipe; a resposta nunca sai sozinha.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_decide_complaint(cp_b, 'released', null);
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
perform public.respond_complaint(cp_b, 'Tx vamos apurar o ocorrido com cuidado e apoio às pessoas.');
execute 'reset role';
select id into v_resp from public.company_responses where complaint_id = cp_b;
select id into v_job from private.ai_jobs where response_id = v_resp;
execute 'set local role service_role';
perform public.ai_claim(20);
v_out := public.ai_apply_response(v_job, jsonb_build_object('adequada', true, 'problemas', '[]'::jsonb,
  'descricao_para_trabalhador', 'A empresa informou que vai apurar o ocorrido com cuidado.', 'confianca', 0.95), meta);
execute 'reset role';
if v_out <> 'kept_high_risk' or (select review_status from public.company_responses where id = v_resp) <> 'in_review' then
  falhas := falhas || jsonb_build_object('resposta de caso de risco alto saiu sozinha', v_out);
end if;

-- 7) Fila da equipe mostra o que a IA reteve, com risco no topo.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
if (select count(*) from public.ops_ai_queue() q where q.complaint_id = any (mine)) < 7 then
  falhas := falhas || jsonb_build_object('fila da IA incompleta', (select count(*) from public.ops_ai_queue() q where q.complaint_id = any (mine)));
end if;
if not exists (select 1 from public.ops_ai_triage(cp_b) t where t.high_risk and t.high_risk_reason like 'Relato de ameaça%') then
  falhas := falhas || jsonb_build_object('motivo do risco ausente para a equipe', true);
end if;

-- 8) Modo assistido: classifica, não libera. Desligado: nada novo e o pendente é descartado.
perform public.ops_set_ai_automation('assist', 'Tx modo assistido no teste.');
if public.ai_automation_mode() is distinct from 'assist' then falhas := falhas || jsonb_build_object('modo público em assist', public.ai_automation_mode()); end if;
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
cp_j := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
perform public.set_complaint_immediate_risk(cp_j, false);
execute 'reset role';
select id into v_job from private.ai_jobs where complaint_id = cp_j;
execute 'set local role service_role';
perform public.ai_claim(20);
v_out := public.ai_apply_complaint(v_job, ok_r, meta);
execute 'reset role';
if v_out <> 'kept_assist' or (select status from public.complaints where id = cp_j) <> 'in_review' then
  falhas := falhas || jsonb_build_object('assist liberou', v_out);
end if;
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_set_ai_automation('on', 'Tx religar para testar o desligamento.');
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
cp_k := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_set_ai_automation('off', 'Tx desligar a triagem automática.');
execute 'reset role';
execute 'set local role service_role';
if exists (select 1 from public.ai_claim(20)) then falhas := falhas || jsonb_build_object('claim com chave off devolveu trabalho', true); end if;
execute 'reset role';
if (select status from private.ai_jobs where complaint_id = cp_k) <> 'skipped' then
  falhas := falhas || jsonb_build_object('pendente não descartado ao desligar', true);
end if;
res := res || jsonb_build_object('casos_do_teste', cardinality(mine) + 4);
