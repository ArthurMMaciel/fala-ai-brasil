-- GERADO por supabase/tests/tx/build.mjs. Não editar: editar pesquisa_checks.sql e as migrations.
-- Migrations: 20261129140000_pesquisa_ambiente_de_trabalho.sql
-- Execução em produção só com liberação escrita do responsável: npx supabase db query --linked < este_arquivo
-- Nada é gravado: subtransação sem COMMIT possível e exceção final. Única sobra: sequências avançadas.
do $tx$
declare
  res jsonb := '{}'::jsonb;
  falhas jsonb := '[]'::jsonb;
  u_w uuid := 'f0000000-0000-0000-0000-000000000061'; u_c uuid := 'f0000000-0000-0000-0000-000000000062'; u_op uuid := 'f0000000-0000-0000-0000-000000000063'; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_c text := '98765007987610'; v_co uuid; v_cp uuid; v_cp2 uuid; v_prev date; v_cur date; n int; r record; v_id uuid; base jsonb; ans jsonb;
begin
  begin  -- trava: nada pode commitar daqui para dentro
    -- Sem lock em 3 s, falha limpa em vez de enfileirar o site atrás do DDL. (statement_timeout não se aplica: o
    -- cronômetro começa no DO, que é a instrução de topo; um SET aqui dentro não o rearma.)
    execute 'set local lock_timeout = ''3s''';

    -- 20261129140000_pesquisa_ambiente_de_trabalho.sql (19 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129140000') then
      res := res || jsonb_build_object('20261129140000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- ADR-0028: pesquisa "Escuta sobre o Ambiente de Trabalho", desvinculada da manifestação e do trabalhador.
-- Modelo aprovado pelo responsável em 2026-11-29 (sessão do Back), com estas decisões: Q2 "Recebi apoio da liderança",
-- item 12 invertido no cálculo e publicação só de trimestres fechados, com no mínimo 5 respostas por grupo.
--
-- Regras:
--   - a resposta guarda só a empresa e o mês (horário de Brasília). Não guarda pessoa, manifestação nem data e hora;
--   - "já respondeu nesta manifestação" fica em tabela à parte, sem nada da resposta e sem id que ligue as duas;
--   - ninguém lê as respostas direto. A empresa vê só agregados de trimestres fechados, separados por ativo e ex
--     (o grupo "prefiro não responder" não aparece, para não ser deduzido por subtração), com piso de 5;
--   - comentário só aparece à empresa depois de aprovado pela equipe, sem data e em ordem aleatória.
-- Rollback: supabase/tests/rollback/20261129140000_rollback.sql.

set local lock_timeout = '5s'$s0$;
      execute $s0$create table private.workplace_survey_responses (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id) on delete cascade,
  period_month date not null check (period_month = date_trunc('month', period_month)::date),
  form_version text not null check (form_version ~ '^[a-z0-9.-]{1,30}$'),
  situation text not null check (situation in ('active', 'former', 'undisclosed')),
  q01 smallint check (q01 between 1 and 5), q02 smallint check (q02 between 1 and 5),
  q03 smallint check (q03 between 1 and 5), q04 smallint check (q04 between 1 and 5),
  q05 smallint check (q05 between 1 and 5), q06 smallint check (q06 between 1 and 5),
  q07 smallint check (q07 between 1 and 5), q08 smallint check (q08 between 1 and 5),
  q09 smallint check (q09 between 1 and 5), q10 smallint check (q10 between 1 and 5),
  q11 smallint check (q11 between 1 and 5), q12 smallint check (q12 between 1 and 5),
  q13 smallint check (q13 between 0 and 5), q14 smallint check (q14 between 0 and 5),  -- 0 = N/A
  q15 text check (q15 in ('yes', 'maybe', 'no')),
  q16 text check (q16 in ('significantly', 'partially', 'no', 'undisclosed')),
  comment text check (comment is null or char_length(comment) between 1 and 1000),
  comment_status text check (comment_status in ('pending', 'approved', 'rejected')),
  check (q16 is null or situation = 'former'),
  check ((comment is null) = (comment_status is null))
)$s0$;
      execute $s0$create index workplace_survey_company_idx on private.workplace_survey_responses (company_id, period_month)$s0$;
      execute $s0$create index workplace_survey_comment_pending_idx on private.workplace_survey_responses (comment_status) where comment_status = 'pending'$s0$;
      execute $s0$alter table private.workplace_survey_responses enable row level security$s0$;
      execute $s0$revoke all on private.workplace_survey_responses from public, anon, authenticated, service_role$s0$;
      execute $s0$create table private.complaint_survey_answered (
  complaint_id uuid primary key references public.complaints (id) on delete cascade
)$s0$;
      execute $s0$alter table private.complaint_survey_answered enable row level security$s0$;
      execute $s0$revoke all on private.complaint_survey_answered from public, anon, authenticated, service_role$s0$;
      execute $s0$-- Valor de 1 a 5 (ou 0 a 5 com N/A) vindo do formulário; nulo = pulou. Qualquer outra coisa é recusada.
create function private.survey_item(p jsonb, p_key text, p_min integer)
returns smallint language plpgsql immutable set search_path = '' as $$
declare v text := p ->> p_key;
begin
  if v is null or btrim(v) = '' then return null; end if;
  if v !~ '^[0-9]$' or v::integer not between p_min and 5 then
    raise exception 'Resposta inválida na pesquisa.' using errcode = '22023';
  end if;
  return v::smallint;
end;
$$$s0$;
      execute $s0$revoke all on function private.survey_item(jsonb, text, integer) from public, anon, authenticated, service_role$s0$;
      execute $s0$-- Resposta do trabalhador, uma por manifestação. p: form_version, situation, q01..q14, q15, q16, comment.
create function public.submit_workplace_survey(p_complaint uuid, p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_company uuid;
  v_situation text := coalesce(nullif(btrim(coalesce(p ->> 'situation', '')), ''), 'undisclosed');
  v_version text := btrim(coalesce(p ->> 'form_version', ''));
  v_q15 text := nullif(btrim(coalesce(p ->> 'q15', '')), '');
  v_q16 text := nullif(btrim(coalesce(p ->> 'q16', '')), '');
  v_comment text := nullif(btrim(coalesce(p ->> 'comment', '')), '');
  q smallint[];
begin
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Pesquisa inválida.' using errcode = '22023'; end if;
  select c.company_id into v_company
  from public.complaints c join public.workers w on w.id = c.worker_id
  where c.id = p_complaint and w.user_id = auth.uid()
  for update of c;
  if v_company is null then raise exception 'Manifestação não encontrada.' using errcode = 'P0002'; end if;

  if v_version !~ '^[a-z0-9.-]{1,30}$' then raise exception 'Versão do formulário inválida.' using errcode = '22023'; end if;
  if v_situation not in ('active', 'former', 'undisclosed') then raise exception 'Situação inválida.' using errcode = '22023'; end if;
  if v_q15 is not null and v_q15 not in ('yes', 'maybe', 'no') then raise exception 'Resposta inválida na pesquisa.' using errcode = '22023'; end if;
  if v_q16 is not null and (v_q16 not in ('significantly', 'partially', 'no', 'undisclosed') or v_situation <> 'former') then
    raise exception 'A pergunta 16 é só para quem já trabalhou na empresa.' using errcode = '22023';
  end if;
  if v_comment is not null and char_length(v_comment) > 1000 then raise exception 'Comentário com mais de 1.000 caracteres.' using errcode = '22023'; end if;

  q := array[private.survey_item(p, 'q01', 1), private.survey_item(p, 'q02', 1), private.survey_item(p, 'q03', 1),
             private.survey_item(p, 'q04', 1), private.survey_item(p, 'q05', 1), private.survey_item(p, 'q06', 1),
             private.survey_item(p, 'q07', 1), private.survey_item(p, 'q08', 1), private.survey_item(p, 'q09', 1),
             private.survey_item(p, 'q10', 1), private.survey_item(p, 'q11', 1), private.survey_item(p, 'q12', 1),
             private.survey_item(p, 'q13', 0), private.survey_item(p, 'q14', 0)];
  if (select bool_and(x is null) from unnest(q) x)
     and v_q15 is null and v_q16 is null and v_comment is null then
    raise exception 'Responda ao menos uma pergunta.' using errcode = '22023';
  end if;

  insert into private.complaint_survey_answered (complaint_id) values (p_complaint) on conflict do nothing;
  if not found then raise exception 'A pesquisa já foi respondida nesta manifestação.' using errcode = 'P0001'; end if;

  insert into private.workplace_survey_responses (company_id, period_month, form_version, situation,
    q01, q02, q03, q04, q05, q06, q07, q08, q09, q10, q11, q12, q13, q14, q15, q16, comment, comment_status)
  values (v_company, date_trunc('month', now() at time zone 'America/Sao_Paulo')::date, v_version, v_situation,
    q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], q[9], q[10], q[11], q[12], q[13], q[14], v_q15, v_q16,
    v_comment, case when v_comment is not null then 'pending' end);
end;
$$$s0$;
      execute $s0$-- O trabalhador sabe se já respondeu nesta manifestação (para a tela não oferecer de novo). Só a própria manifestação.
create function public.my_survey_answered(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.complaint_survey_answered a
                 join public.complaints c on c.id = a.complaint_id join public.workers w on w.id = c.worker_id
                 where a.complaint_id = p_complaint and w.user_id = auth.uid());
$$$s0$;
      execute $s0$-- Agregados para a empresa: só trimestres fechados, grupos ativo e ex com 5 ou mais respostas.
-- metric: leadership, workload, respect, recognition, trust, wellbeing (média 1 a 5, item 12 invertido),
-- safety (itens 13 e 14, dimensão própria), recommend_yes|maybe|no (% de quem respondeu Q15),
-- exit_significantly|partially|no (% de quem respondeu Q16, só ex). Grupo abaixo do piso: uma linha 'insufficient'.
create function public.company_survey_summary(p_company uuid)
returns table (quarter text, situation text, metric text, value numeric, respondents integer, no_answer_rate numeric)
language plpgsql stable security definer set search_path = '' as $$
declare v_current date := date_trunc('quarter', now() at time zone 'America/Sao_Paulo')::date;
begin
  if not public.is_verified_company_user(p_company) then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  with r as (
    select to_char(date_trunc('quarter', s.period_month), 'YYYY') || '-T' || to_char(date_trunc('quarter', s.period_month), 'Q') as qt,
           s.situation as sit, s.*
    from private.workplace_survey_responses s
    where s.company_id = p_company and s.situation in ('active', 'former')
      and date_trunc('quarter', s.period_month)::date < v_current
  ),
  g as (select qt, sit, count(*)::int as n from r group by qt, sit),
  items as (
    select r.qt, r.sit, d.metric, d.v
    from r cross join lateral (values
      ('leadership', r.q01), ('leadership', r.q02),
      ('workload', r.q03), ('workload', r.q04), ('workload', r.q05),
      ('respect', r.q06), ('respect', r.q07), ('respect', r.q08),
      ('recognition', r.q09), ('trust', r.q10),
      ('wellbeing', r.q11), ('wellbeing', (6 - r.q12)::smallint),
      ('safety', nullif(r.q13, 0)), ('safety', nullif(r.q14, 0))
    ) d(metric, v)
  ),
  na as (  -- N/A (0) não conta como não resposta
    select r.qt, r.sit, count(*) filter (where r.q13 = 0) + count(*) filter (where r.q14 = 0) as na_safety
    from r group by r.qt, r.sit
  ),
  dims as (
    select i.qt, i.sit, i.metric, round(avg(i.v), 2) as value,
           round((count(*) filter (where i.v is null) - case when i.metric = 'safety' then max(na.na_safety) else 0 end)::numeric
                 / nullif(count(*) - case when i.metric = 'safety' then max(na.na_safety) else 0 end, 0), 3) as nar
    from items i join na on na.qt = i.qt and na.sit = i.sit
    group by i.qt, i.sit, i.metric
  ),
  q15 as (
    select r.qt, r.sit, 'recommend_' || r.q15 as metric,
           round(100.0 * count(*) / sum(count(*)) over (partition by r.qt, r.sit), 1) as value
    from r where r.q15 is not null group by r.qt, r.sit, r.q15
  ),
  q16 as (
    select r.qt, r.sit, 'exit_' || r.q16 as metric,
           round(100.0 * count(*) / sum(count(*)) over (partition by r.qt, r.sit), 1) as value
    from r where r.q16 in ('significantly', 'partially', 'no') group by r.qt, r.sit, r.q16
  )
  select d.qt, d.sit, d.metric, d.value, g.n, d.nar from dims d join g using (qt, sit) where g.n >= 5
  union all
  select x.qt, x.sit, x.metric, x.value, g.n, null from (select * from q15 union all select * from q16) x
    join g using (qt, sit) where g.n >= 5
  union all
  select g.qt, g.sit, 'insufficient', null, null, null from g where g.n < 5
  order by 1, 2, 3;
end;
$$$s0$;
      execute $s0$-- Comentários aprovados, sem data e em ordem aleatória, só de grupos (trimestre fechado e situação) com 5 ou mais.
create function public.company_survey_comments(p_company uuid)
returns table (comment text)
language plpgsql volatile security definer set search_path = '' as $$
declare v_current date := date_trunc('quarter', now() at time zone 'America/Sao_Paulo')::date;
begin
  if not public.is_verified_company_user(p_company) then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  with r as (
    select date_trunc('quarter', s.period_month) as qt, s.situation as sit, s.comment, s.comment_status
    from private.workplace_survey_responses s
    where s.company_id = p_company and s.situation in ('active', 'former')
      and date_trunc('quarter', s.period_month)::date < v_current
  ),
  ok as (select qt, sit from r group by qt, sit having count(*) >= 5)
  select r.comment from r join ok using (qt, sit) where r.comment_status = 'approved'
  order by random();
end;
$$$s0$;
      execute $s0$-- Revisão dos comentários pela equipe: empresa e mês, nada da manifestação nem da pessoa.
create function public.ops_list_survey_comments()
returns table (response_id uuid, company_name text, period_month date, comment text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select s.id, coalesce(c.trade_name, c.legal_name), s.period_month, s.comment
  from private.workplace_survey_responses s join public.companies c on c.id = s.company_id
  where s.comment_status = 'pending'
  order by s.period_month, c.legal_name;
end;
$$$s0$;
      execute $s0$create function public.ops_decide_survey_comment(p_response uuid, p_decision text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_decision not in ('approved', 'rejected') then raise exception 'Decisão inválida.' using errcode = '22023'; end if;
  update private.workplace_survey_responses set comment_status = p_decision
  where id = p_response and comment_status = 'pending';
  if not found then raise exception 'Comentário não encontrado ou já revisado.' using errcode = 'P0002'; end if;
end;
$$$s0$;
      execute $s0$revoke all on function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text) from public, anon, service_role$s0$;
      execute $s0$grant execute on function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text) to authenticated$s0$;
      res := res || jsonb_build_object('20261129140000', 'aplicada na transação de teste');
    end if;

    -- Verificações (pesquisa_checks.sql)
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
    

    execute 'reset role';
    res := res || jsonb_build_object('falhas', falhas, 'aprovado', jsonb_array_length(falhas) = 0);
    raise exception 'RESULTADOS %', res;
  exception when others then
    if sqlerrm like 'RESULTADOS %' then raise; end if;
    raise exception 'ABORTADO (nada gravado): % [%]', sqlerrm, sqlstate;
  end;
end $tx$;
