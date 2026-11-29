-- declare: u_c uuid := 'f0000000-0000-0000-0000-000000000081'; u_w uuid := 'f0000000-0000-0000-0000-000000000082'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; base jsonb; r jsonb; r2 jsonb; v_cp uuid; v_cp2 uuid; v_conf uuid; v_prot text; v_key text; v_conf_prot text; n int; v_ev uuid; v_prot2 text; v_key2 text; v_job uuid; v_out text; ok_r jsonb; meta jsonb;
-- Verificações de 20261129220000 (manifestação anônima, ADR-0030). Precisa de 20261129180000 (IA) e 20261129200000
-- (alerta). CPF e CNPJ de teste só na transação; contas .invalid. Tudo desfeito no fim.
if exists (select 1 from public.workers where cpf = '31415926590') or exists (select 1 from public.companies where cnpj = '98765004987687') then
  raise exception 'Valor de teste já existe; troque o CPF/CNPJ do teste.'; end if;
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-an-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx Anonima Empresa Ltda', 'cnpj', '98765004987687', 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-an-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx Anonima Trabalhador', 'cpf', '31415926590', 'address', addr)), now(), now());
select company_id into v_co from public.company_users where user_id = u_c;
base := jsonb_build_object('company_id', v_co, 'category', 'Carga de trabalho', 'title', 'Tx anonima',
  'original_content', 'Tx relato anonimo original.', 'shared_content', 'Tx versao compartilhavel anonima.');
update private.ai_settings set automation = 'assist' where id;  -- IA ligada só nesta transação

-- 1) Só a Edge Function (service_role) cria; o site (anon) e uma conta (authenticated) não.
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
begin perform public.anon_create_complaint(base, true, 'aaaaaaaaaaaaaaaa'); falhas := falhas || jsonb_build_object('anon criou direto', true);
exception when insufficient_privilege then null; end;
execute 'reset role';
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
begin perform public.anon_create_complaint(base, true, 'aaaaaaaaaaaaaaaa'); falhas := falhas || jsonb_build_object('conta criou anônima direto', true);
exception when insufficient_privilege then null; end;
execute 'reset role';

execute 'set local role service_role';
perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
r := public.anon_create_complaint(base, true, 'aaaaaaaaaaaaaaaa');
execute 'reset role';
v_prot := r ->> 'protocol'; v_key := r ->> 'key';
select id into v_cp from public.complaints where protocol = v_prot;
if v_key !~ '^[A-HJKMNP-Z2-9]{20}$' then falhas := falhas || jsonb_build_object('formato da chave', v_key is not null); end if;
if not exists (select 1 from public.complaints where id = v_cp and mode = 'anonymous' and worker_id is null and status = 'in_review') then
  falhas := falhas || jsonb_build_object('caso anônimo gravado (modo, sem trabalhador, em revisão)', false); end if;
if not exists (select 1 from private.anonymous_access where complaint_id = v_cp and key_hash = encode(extensions.digest(v_key, 'sha256'), 'hex') and last_access_on is null) then
  falhas := falhas || jsonb_build_object('só o hash da chave guardado', false); end if;
if exists (select 1 from private.ai_jobs where complaint_id = v_cp) then falhas := falhas || jsonb_build_object('anônima foi para a fila da IA', true); end if;

-- 2) Sigilosa continua igual e vai para a IA quando ligada.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
v_conf := public.create_complaint(base, true);
execute 'reset role';
select protocol into v_conf_prot from public.complaints where id = v_conf;
if not exists (select 1 from public.complaints where id = v_conf and mode = 'confidential' and worker_id is not null) then
  falhas := falhas || jsonb_build_object('sigilosa com trabalhador', false); end if;
if not exists (select 1 from private.ai_jobs where complaint_id = v_conf) then falhas := falhas || jsonb_build_object('sigilosa não foi para a fila da IA', true); end if;

-- 3) Acompanhamento pelo site (anon): chave com minúsculas e traços vale; chave errada e protocolo sigiloso não.
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
r2 := public.anon_get_complaint(lower(v_prot), lower(substr(v_key, 1, 5) || '-' || substr(v_key, 6, 5) || ' ' || substr(v_key, 11)));
if r2 -> 'complaint' ->> 'protocol' is distinct from v_prot or r2 ->> 'original' is distinct from 'Tx relato anonimo original.'
   or r2 ->> 'shared' is distinct from 'Tx versao compartilhavel anonima.' or jsonb_array_length(r2 -> 'events') <> 2
   or r2 -> 'complaint' ->> 'company_name' is null then
  falhas := falhas || jsonb_build_object('leitura do caso por protocolo e chave', r2 -> 'complaint'); end if;
if coalesce(current_setting('app.anon_complaint', true), '') <> '' then falhas := falhas || jsonb_build_object('caso continuou aberto depois da leitura', true); end if;
begin perform public.anon_get_complaint(v_prot, repeat('A', 20)); falhas := falhas || jsonb_build_object('chave errada aceita', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.anon_get_complaint(v_conf_prot, v_key); falhas := falhas || jsonb_build_object('protocolo sigiloso aberto com chave de outro caso', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.anon_share_complaint(v_conf_prot, v_key, 'Tx tentativa de mexer em outro caso.'); falhas := falhas || jsonb_build_object('ação em caso sigiloso', true);
exception when sqlstate 'P0001' then null; end;
execute 'reset role';
if not exists (select 1 from private.anonymous_access where complaint_id = v_cp and last_access_on = current_date) then
  falhas := falhas || jsonb_build_object('data do último acesso', false); end if;

-- 4) Uma conta de trabalhador não mexe no caso anônimo.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
if public.owns_complaint(v_cp) is distinct from false then falhas := falhas || jsonb_build_object('dono do caso anônimo para a conta (esperado false, nunca nulo)', coalesce(public.owns_complaint(v_cp)::text, 'nulo')); end if;
if public.my_survey_answered(v_cp) is distinct from false then falhas := falhas || jsonb_build_object('pesquisa respondida do caso anônimo para a conta (esperado false, nunca nulo)', coalesce(public.my_survey_answered(v_cp)::text, 'nulo')); end if;
if public.owns_complaint(v_conf) is distinct from true then falhas := falhas || jsonb_build_object('dono da sigilosa para o trabalhador (esperado true)', true); end if;
begin perform public.close_complaint(v_cp, null); falhas := falhas || jsonb_build_object('conta encerrou o caso anônimo', true);
exception when sqlstate 'P0001' then null; end;
select count(*) into n from public.complaints where id = v_cp;  -- RLS: a conta não lê
if n <> 0 then falhas := falhas || jsonb_build_object('conta lê o caso anônimo', n); end if;
execute 'reset role';

-- 4b) Marcador forjado: set_config de fora não abre o caso (conta de trabalhador, conta da empresa e site).
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
perform set_config('app.anon_complaint', v_cp::text, true);
select count(*) into n from public.complaints where id = v_cp;
if n <> 0 then falhas := falhas || jsonb_build_object('marcador forjado: trabalhador lê o caso', n); end if;
select count(*) into n from public.complaint_shared_versions where complaint_id = v_cp;
if n <> 0 then falhas := falhas || jsonb_build_object('marcador forjado: trabalhador lê a versão compartilhada', n); end if;
begin perform public.set_complaint_immediate_risk(v_cp, true); falhas := falhas || jsonb_build_object('marcador forjado: risco marcado', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.share_complaint(v_cp, 'Tx tentativa com marcador forjado.'); falhas := falhas || jsonb_build_object('marcador forjado: ação no caso', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.close_complaint(v_cp, null); falhas := falhas || jsonb_build_object('marcador forjado: encerrou o caso', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.submit_workplace_survey(v_cp, jsonb_build_object('form_version', 'v1-2026-11', 'q01', 4)); falhas := falhas || jsonb_build_object('marcador forjado: respondeu a pesquisa', true);
exception when sqlstate 'P0002' then null; end;
-- Prova de outra transação (txid seguinte), calculada aqui com o segredo: não vale.
execute 'reset role';
perform set_config('app.anon_proof', encode(extensions.hmac(convert_to(v_cp::text || ':' || (txid_current() + 1)::text, 'UTF8'),
  (select secret from private.anon_secret where id), 'sha256'), 'hex'), true);
execute 'set local role authenticated';
if public.owns_complaint(v_cp) is distinct from false then falhas := falhas || jsonb_build_object('prova de outra transação aceita (ou nulo)', true); end if;
execute 'reset role';
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
select count(*) into n from public.complaint_shared_versions where complaint_id = v_cp;
if n <> 0 then falhas := falhas || jsonb_build_object('marcador forjado: empresa lê a versão compartilhada pela tabela', n); end if;
begin perform public.share_complaint(v_cp, 'Tx tentativa da empresa com marcador.'); falhas := falhas || jsonb_build_object('marcador forjado: empresa age no caso', true);
exception when sqlstate 'P0001' then null; end;
execute 'reset role';
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
begin
  select count(*) into n from public.complaints where id = v_cp;
  if n <> 0 then falhas := falhas || jsonb_build_object('marcador forjado: site lê o caso', n); end if;
exception when insufficient_privilege then null; end;
execute 'reset role';
-- Marcador vazio (sobra de transação anterior na mesma conexão): leitura comum do dono roda sem erro.
perform set_config('app.anon_complaint', '', true);
perform set_config('app.anon_proof', '', true);
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
begin
  select count(*) into n from public.complaints where id = v_conf;
  if n <> 1 then falhas := falhas || jsonb_build_object('marcador vazio: dono não lê o próprio caso', n); end if;
exception when others then falhas := falhas || jsonb_build_object('marcador vazio quebrou a leitura', sqlerrm); end;
execute 'reset role';

-- 5) Liberação pela equipe: aviso à empresa sim, aviso a trabalhador não; fora das estatísticas de resposta.
update public.complaints set status = 'shared' where id = v_cp;
insert into public.complaint_events (complaint_id, status, actor, note) values (v_cp, 'shared', 'platform', 'Tx liberada.') returning id into v_ev;
if not exists (select 1 from private.notification_outbox where dedupe_key = 'company_update:' || v_ev) then
  falhas := falhas || jsonb_build_object('aviso à empresa na liberação da anônima', false); end if;
if exists (select 1 from private.notification_outbox where dedupe_key = 'worker_update:' || v_ev) then
  falhas := falhas || jsonb_build_object('aviso a trabalhador na anônima', true); end if;
if exists (select 1 from private.company_response_stats() s where s.company_id = v_co) then
  falhas := falhas || jsonb_build_object('anônima nas estatísticas de resposta', true); end if;

-- 6) Ações pelo site: risco imediato (alerta à equipe), pesquisa e encerramento.
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
perform public.anon_set_immediate_risk(v_prot, v_key, true);
perform public.anon_submit_survey(v_prot, v_key, jsonb_build_object('form_version', 'v1-2026-11', 'situation', 'active', 'q01', 4));
r2 := public.anon_get_complaint(v_prot, v_key);
perform public.anon_close_complaint(v_prot, v_key, 'yes');
execute 'reset role';
if not exists (select 1 from public.complaints where id = v_cp and immediate_risk and status = 'closed' and worker_feedback = 'yes') then
  falhas := falhas || jsonb_build_object('risco e encerramento pelo site', false); end if;
if not exists (select 1 from private.notification_outbox where complaint_id = v_cp and kind = 'team_alert') then
  falhas := falhas || jsonb_build_object('alerta à equipe na anônima', false); end if;
if not exists (select 1 from public.ai_decisions where complaint_id = v_cp and job_id is null and outcome = 'kept_high_risk') then
  falhas := falhas || jsonb_build_object('kept_high_risk da anônima', false); end if;
-- Risco pelo site com chave errada: recusado. Direto, sem protocolo e chave: o site (anon) não chama.
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
begin perform public.anon_set_immediate_risk(v_prot, repeat('B', 20), true); falhas := falhas || jsonb_build_object('risco com chave errada aceito', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.set_complaint_immediate_risk(v_cp, true); falhas := falhas || jsonb_build_object('anon chamou set_complaint_immediate_risk', true);
exception when insufficient_privilege then null; end;
begin perform private.anon_open(v_prot, v_key); falhas := falhas || jsonb_build_object('anon chamou private.anon_open', true);
exception when insufficient_privilege then null; end;
begin perform private.apply_immediate_risk(v_cp, true); falhas := falhas || jsonb_build_object('anon chamou private.apply_immediate_risk', true);
exception when insufficient_privilege then null; end;
execute 'reset role';
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
begin perform private.anon_open(v_prot, v_key); falhas := falhas || jsonb_build_object('conta chamou private.anon_open', true);
exception when insufficient_privilege then null; end;
begin perform private.apply_immediate_risk(v_cp, true); falhas := falhas || jsonb_build_object('conta chamou private.apply_immediate_risk', true);
exception when insufficient_privilege then null; end;
-- A conta não marca risco no caso anônimo pela função pública.
begin perform public.set_complaint_immediate_risk(v_cp2, true); falhas := falhas || jsonb_build_object('conta marcou risco no caso anônimo', true);
exception when sqlstate 'P0001' then null; end;
execute 'reset role';
if (r2 ->> 'survey_answered')::boolean is distinct from true or (r2 -> 'complaint' ->> 'immediate_risk')::boolean is distinct from true then
  falhas := falhas || jsonb_build_object('pesquisa e risco na leitura', r2 ->> 'survey_answered'); end if;

-- 6b) IA, segunda camada: com a chave em 'on' e um trabalho inserido à mão, a anônima não é liberada; a sigilosa, com o
-- mesmo resultado, é (controle: o resultado seria de liberação).
ok_r := jsonb_build_object(
  'fatores', jsonb_build_array(jsonb_build_object('codigo', 'RP10', 'situacao_relatada', 'O relato descreve metas que exigem horas extras.',
                                                  'verificar', 'Verificar a distribuição de tarefas e o registro de jornada.')),
  'prioridade', 'media', 'risco_alto', jsonb_build_object('sim', false, 'motivo', '', 'categorias', '[]'::jsonb),
  'confianca', 0.9, 'fora_de_escopo', false);
meta := jsonb_build_object('model_requested', 'gpt-4.1', 'model_returned', 'gpt-4.1-2025-04-14', 'prompt_version', 'rp-2026-11-29.2',
  'prompt_sha256', repeat('a', 64), 'local_flags', '[]'::jsonb, 'input_tokens', 1800, 'cached_input_tokens', 0, 'output_tokens', 300, 'latency_ms', 2100);
update private.ai_settings set automation = 'on' where id;
execute 'set local role service_role';
perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
r := public.anon_create_complaint(base, true, 'eeeeeeeeeeeeeeee');  -- 2ª anônima da empresa
execute 'reset role';
v_prot2 := r ->> 'protocol'; v_key2 := r ->> 'key';
select id into v_cp2 from public.complaints where protocol = v_prot2;
if exists (select 1 from private.ai_jobs where complaint_id = v_cp2) then falhas := falhas || jsonb_build_object('anônima na fila da IA com a chave em on', true); end if;
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
perform public.anon_set_immediate_risk(v_prot2, v_key2, false);
execute 'reset role';
insert into private.ai_jobs (kind, complaint_id, status, claimed_at) values ('classify_complaint', v_cp2, 'sending', now()) returning id into v_job;
execute 'set local role service_role';
v_out := public.ai_apply_complaint(v_job, ok_r, meta);
execute 'reset role';
if v_out <> 'kept_flagged' or not exists (select 1 from public.complaints where id = v_cp2 and status = 'in_review')
   or not exists (select 1 from public.ai_decisions where job_id = v_job and local_flags = '{anonymous_case}' and outcome = 'kept_flagged')
   or exists (select 1 from public.complaint_ai_classifications where complaint_id = v_cp2) then
  falhas := falhas || jsonb_build_object('IA liberou ou não marcou a anônima (trabalho inserido à mão)', v_out); end if;
-- Controle com a sigilosa.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
perform public.set_complaint_immediate_risk(v_conf, false);
execute 'reset role';
update private.ai_jobs set status = 'sending', claimed_at = now() where complaint_id = v_conf and status = 'pending' returning id into v_job;
execute 'set local role service_role';
v_out := public.ai_apply_complaint(v_job, ok_r, meta);
execute 'reset role';
if v_out is distinct from 'released' then falhas := falhas || jsonb_build_object('controle: sigilosa com o mesmo resultado não foi liberada', v_out); end if;
-- Claim: trabalho pendente de caso anônimo vira 'skipped' e não sai para a IA.
insert into private.ai_jobs (kind, complaint_id) values ('classify_complaint', v_cp2) returning id into v_job;
execute 'set local role service_role';
select count(*) into n from public.ai_claim(20) c where c.job_id = v_job or c.shared_text = 'Tx versao compartilhavel anonima.';
execute 'reset role';
if n <> 0 or not exists (select 1 from private.ai_jobs where id = v_job and status = 'skipped') then
  falhas := falhas || jsonb_build_object('claim reservou trabalho de caso anônimo', n); end if;

-- Resposta a caso anônimo: nem a fila nem o apply a liberam; nada de conferência da IA gravada.
insert into public.company_responses (complaint_id, company_id, content, review_status)
values (v_cp2, v_co, 'Tx resposta da empresa ao caso anonimo, com providencias.', 'in_review') returning id into v_ev;
if exists (select 1 from private.ai_jobs where response_id = v_ev) then falhas := falhas || jsonb_build_object('resposta a anônima na fila da IA', true); end if;
insert into private.ai_jobs (kind, complaint_id, response_id, status, claimed_at) values ('check_response', v_cp2, v_ev, 'sending', now()) returning id into v_job;
execute 'set local role service_role';
v_out := public.ai_apply_response(v_job, jsonb_build_object('adequada', true, 'problemas', '[]'::jsonb,
  'descricao_para_trabalhador', 'A empresa informou providencias sobre a situacao relatada.', 'confianca', 0.95), meta);
execute 'reset role';
if v_out <> 'kept_flagged' or not exists (select 1 from public.company_responses where id = v_ev and review_status = 'in_review')
   or exists (select 1 from public.company_response_ai_checks where response_id = v_ev)
   or not exists (select 1 from public.ai_decisions where job_id = v_job and kind = 'check_response' and local_flags = '{anonymous_case}' and outcome = 'kept_flagged') then
  falhas := falhas || jsonb_build_object('IA liberou ou conferiu resposta a caso anônimo', v_out); end if;

-- Avaliação da resposta: com marcador forjado, recusada; pelo site com protocolo e chave, gravada sem trabalhador.
update public.company_responses set review_status = 'released', released_at = now() where id = v_ev;
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
perform set_config('app.anon_complaint', v_cp2::text, true);
begin perform public.rate_response(v_ev, 'yes', null); falhas := falhas || jsonb_build_object('marcador forjado: avaliou a resposta', true);
exception when sqlstate 'P0001' then null; end;
perform set_config('app.anon_complaint', '', true);
execute 'reset role';
execute 'set local role anon';
perform set_config('request.jwt.claims', '{"role":"anon"}', true);
begin perform public.anon_rate_response(v_prot2, v_key2, v_ev, 'partial', 'Tx avaliacao anonima.');
exception when others then falhas := falhas || jsonb_build_object('avaliação anônima recusada', sqlerrm); end;
r2 := public.anon_get_complaint(v_prot2, v_key2);
execute 'reset role';
if not exists (select 1 from public.response_ratings where response_id = v_ev and worker_id is null and rating = 'partial')
   or jsonb_array_length(r2 -> 'ratings') <> 1 or jsonb_array_length(r2 -> 'responses') <> 1 then
  falhas := falhas || jsonb_build_object('avaliação anônima da resposta', r2 -> 'ratings'); end if;

-- 7) Limites: 3 por IP por hora; 5 anônimas por empresa por dia (já há 2 nesta empresa).
execute 'set local role service_role';
perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
for i in 1..3 loop perform public.anon_create_complaint(base, false, 'bbbbbbbbbbbbbbbb'); end loop;
begin perform public.anon_create_complaint(base, false, 'bbbbbbbbbbbbbbbb'); falhas := falhas || jsonb_build_object('4º envio do mesmo IP aceito', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.anon_create_complaint(base, false, 'dddddddddddddddd'); falhas := falhas || jsonb_build_object('6ª anônima da empresa no dia aceita', true);
exception when sqlstate 'P0001' then null; end;
begin perform public.anon_create_complaint(base, false, 'nao-e-hex'); falhas := falhas || jsonb_build_object('HMAC inválido aceito', true);
exception when sqlstate 'P0001' then null; end;
execute 'reset role';
select count(*) into n from public.complaints where company_id = v_co and mode = 'anonymous';
if n <> 5 then falhas := falhas || jsonb_build_object('anônimas da empresa (esperado 5)', n); end if;
if exists (select 1 from private.ai_jobs j join public.complaints c on c.id = j.complaint_id where c.mode = 'anonymous' and c.id <> v_cp2) then
  falhas := falhas || jsonb_build_object('anônima na fila da IA', true); end if;

-- 8) Operação: só a equipe pergunta se o caso é anônimo.
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
begin perform public.ops_complaint_is_anonymous(v_cp); falhas := falhas || jsonb_build_object('conta comum consulta o modo', true);
exception when insufficient_privilege then null; end;
execute 'reset role';
res := res || jsonb_build_object('verificações da manifestação anônima', 'executadas');
