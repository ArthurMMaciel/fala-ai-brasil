-- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000061'; u_c uuid := 'f0000000-0000-0000-0000-000000000062'; u_op uuid := 'f0000000-0000-0000-0000-000000000063'; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_c text := '98765007987610'; v_co uuid; v_cp uuid; v_cp2 uuid; v_prev date; v_cur date; n int; r record; v_id uuid; base jsonb; ans jsonb;
-- Verificações de 20261129140000 (pesquisa de ambiente de trabalho, ADR-0028). CNPJ de teste conferido como inexistente
-- (404 em 2026-11-18); CPF de teste só na transação. Tudo desfeito no fim.
if exists (select 1 from public.companies where cnpj = cnpj_c) or exists (select 1 from public.workers where cpf = '31415926590') then
  raise exception 'Valor de teste já existe; troque o CNPJ/CPF do teste.';
end if;
v_cur := date_trunc('month', now() at time zone 'America/Sao_Paulo')::date;
v_prev := date_trunc('month', date_trunc('quarter', now() at time zone 'America/Sao_Paulo') - interval '1 month')::date;
base := jsonb_build_object('category', 'Carga de trabalho', 'title', 'Tx pesquisa', 'original_content', 'Tx relato.', 'shared_content', 'Tx relato.');
ans := jsonb_build_object('form_version', 'v1-2026-11', 'situation', 'active', 'q01', 4, 'q02', 4, 'q03', 4, 'q04', 4, 'q05', 4, 'q06', 4,
  'q07', 4, 'q08', 4, 'q09', 4, 'q10', 4, 'q11', 4, 'q12', 2, 'q13', 0, 'q14', 5, 'q15', 'yes', 'comment', 'Tx comentário aprovado.');
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-pq-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx Pesquisa Trabalhador', 'cpf', '31415926590', 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-pq-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx Pesquisa Empresa Ltda', 'cnpj', cnpj_c, 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-pq-op@teste.invalid', '{}', now(), now());
insert into private.platform_admins (user_id) values (u_op);
select company_id into v_co from public.company_users where user_id = u_c;

execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
perform public.ops_verify_representative(v_co, u_c, 'verified', 'callback', 'Tx ligação ao telefone do site', null);
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
v_cp := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
v_cp2 := public.create_complaint(base || jsonb_build_object('company_id', v_co), true);
-- Recusas antes de gravar.
begin perform public.submit_workplace_survey(v_cp, jsonb_build_object('form_version', 'v1-2026-11'));
  falhas := falhas || jsonb_build_object('pesquisa vazia aceita', true); exception when others then null; end;
begin perform public.submit_workplace_survey(v_cp, ans || jsonb_build_object('q16', 'partially'));
  falhas := falhas || jsonb_build_object('Q16 para ativo aceita', true); exception when others then null; end;
begin perform public.submit_workplace_survey(v_cp, ans || jsonb_build_object('q03', 7));
  falhas := falhas || jsonb_build_object('valor 7 aceito', true); exception when others then null; end;
begin perform public.submit_workplace_survey(v_cp, ans || jsonb_build_object('q05', 0));
  falhas := falhas || jsonb_build_object('N/A fora dos itens 13 e 14 aceito', true); exception when others then null; end;
if public.my_survey_answered(v_cp) then falhas := falhas || jsonb_build_object('recusa marcou como respondida', true); end if;
-- Resposta válida; a segunda na mesma manifestação é recusada.
perform public.submit_workplace_survey(v_cp, ans);
if not public.my_survey_answered(v_cp) then falhas := falhas || jsonb_build_object('não marcou como respondida', true); end if;
begin perform public.submit_workplace_survey(v_cp, ans);
  falhas := falhas || jsonb_build_object('segunda resposta na mesma manifestação aceita', true); exception when others then null; end;
-- Outra pessoa não responde por manifestação alheia, nem sabe se foi respondida.
perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
begin perform public.submit_workplace_survey(v_cp2, ans);
  falhas := falhas || jsonb_build_object('resposta por manifestação alheia aceita', true); exception when others then null; end;
if public.my_survey_answered(v_cp) then falhas := falhas || jsonb_build_object('empresa vê se a manifestação respondeu', true); end if;
-- Ninguém lê as tabelas direto.
begin select count(*) into n from private.workplace_survey_responses;
  falhas := falhas || jsonb_build_object('authenticated lê as respostas', true); exception when insufficient_privilege then null; end;
begin select count(*) into n from private.complaint_survey_answered;
  falhas := falhas || jsonb_build_object('authenticated lê o indicador', true); exception when insufficient_privilege then null; end;
execute 'reset role';

-- A resposta não guarda pessoa, manifestação nem data e hora.
if exists (select 1 from information_schema.columns where table_schema = 'private' and table_name = 'workplace_survey_responses'
           and column_name in ('user_id', 'worker_id', 'complaint_id', 'created_at', 'updated_at')) then
  falhas := falhas || jsonb_build_object('resposta com chave de pessoa, manifestação ou data', true); end if;
if exists (select 1 from information_schema.columns where table_schema = 'private' and table_name = 'complaint_survey_answered'
           and column_name <> 'complaint_id') then
  falhas := falhas || jsonb_build_object('indicador com coluna além da manifestação', true); end if;
select * into r from private.workplace_survey_responses where company_id = v_co;
if r.period_month is distinct from v_cur or r.comment_status is distinct from 'pending' or r.q13 is distinct from 0::smallint then
  falhas := falhas || jsonb_build_object('resposta gravada errada (mês, comentário ou N/A)', true); end if;

-- Agregado: 6 ativos no trimestre fechado anterior, 2 ex (abaixo do piso) e 1 ativo no trimestre corrente.
update private.workplace_survey_responses set period_month = v_prev where company_id = v_co;
insert into private.workplace_survey_responses (company_id, period_month, form_version, situation, q01, q02, q03, q04, q05, q06, q07, q08, q09, q10, q11, q12, q13, q14, q15)
select v_co, v_prev, 'v1-2026-11', 'active', 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 2, 5, null, 'no' from generate_series(1, 5);
insert into private.workplace_survey_responses (company_id, period_month, form_version, situation, q01, q16, comment, comment_status)
select v_co, v_prev, 'v1-2026-11', 'former', 1, 'significantly', 'Tx comentário de grupo pequeno.', 'approved' from generate_series(1, 2);
insert into private.workplace_survey_responses (company_id, period_month, form_version, situation, q01)
values (v_co, v_cur, 'v1-2026-11', 'active', 1);
insert into private.workplace_survey_responses (company_id, period_month, form_version, situation, q01, comment, comment_status)
values (v_co, v_prev, 'v1-2026-11', 'undisclosed', 1, 'Tx comentário pendente.', 'pending');

execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_op, 'role', 'authenticated')::text, true);
select response_id into v_id from public.ops_list_survey_comments() where comment = 'Tx comentário aprovado.';
if v_id is null then falhas := falhas || jsonb_build_object('equipe não vê o comentário pendente', true); end if;
perform public.ops_decide_survey_comment(v_id, 'approved');
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
begin perform public.ops_decide_survey_comment(v_id, 'rejected');
  falhas := falhas || jsonb_build_object('trabalhador revisa comentário', true); exception when others then null; end;
begin perform public.company_survey_summary(v_co);
  falhas := falhas || jsonb_build_object('trabalhador lê o agregado da empresa', true); exception when others then null; end;

perform set_config('request.jwt.claims', json_build_object('sub', u_c, 'role', 'authenticated')::text, true);
select * into r from public.company_survey_summary(v_co) s where s.situation = 'active' and s.metric = 'wellbeing';
if r.respondents is distinct from 6 or r.value is distinct from 4.00 then
  falhas := falhas || jsonb_build_object('bem-estar ativo (6 respostas, item 12 invertido = 4,00)', coalesce(r.value::text, 'nulo') || '/' || coalesce(r.respondents::text, 'nulo')); end if;
select * into r from public.company_survey_summary(v_co) s where s.situation = 'active' and s.metric = 'safety';
if r.value is distinct from 5.00 or r.no_answer_rate is distinct from 0.455 then
  falhas := falhas || jsonb_build_object('segurança com N/A fora da média e da não resposta', coalesce(r.value::text, 'nulo') || '/' || coalesce(r.no_answer_rate::text, 'nulo')); end if;
select value into r from public.company_survey_summary(v_co) s where s.situation = 'active' and s.metric = 'recommend_no';
if r.value is distinct from 83.3 then falhas := falhas || jsonb_build_object('Q15 em percentual', r.value); end if;
if not exists (select 1 from public.company_survey_summary(v_co) s where s.situation = 'former' and s.metric = 'insufficient' and s.respondents is null and s.value is null)
   or exists (select 1 from public.company_survey_summary(v_co) s where s.situation = 'former' and s.metric <> 'insufficient') then
  falhas := falhas || jsonb_build_object('grupo de ex abaixo de 5 com dados', true); end if;
if exists (select 1 from public.company_survey_summary(v_co) s where s.situation = 'undisclosed') then
  falhas := falhas || jsonb_build_object('grupo prefiro não responder aparece', true); end if;
select count(*) into n from public.company_survey_comments(v_co);
if n <> 1 or not exists (select 1 from public.company_survey_comments(v_co) c where c.comment = 'Tx comentário aprovado.') then
  falhas := falhas || jsonb_build_object('comentários da empresa (só o aprovado de grupo com 5 ou mais)', n); end if;
execute 'reset role';
res := res || jsonb_build_object('verificações da pesquisa', 'executadas');
