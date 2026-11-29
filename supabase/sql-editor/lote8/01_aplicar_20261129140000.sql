-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129140000_pesquisa_ambiente_de_trabalho.sql. Não editar à mão.
-- Passo 01 de 01. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261129140000.sql (todas as linhas com ok = true).
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129140000') then
    raise exception 'A migration 20261129140000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129130000') then
    raise exception 'Falta a 20261129130000 (passo anterior). Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129140000_pesquisa_ambiente_de_trabalho.sql (19 instruções) ========
-- ADR-0028: pesquisa "Escuta sobre o Ambiente de Trabalho", desvinculada da manifestação e do trabalhador.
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

set local lock_timeout = '5s';

create table private.workplace_survey_responses (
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
);
create index workplace_survey_company_idx on private.workplace_survey_responses (company_id, period_month);
create index workplace_survey_comment_pending_idx on private.workplace_survey_responses (comment_status) where comment_status = 'pending';
alter table private.workplace_survey_responses enable row level security;
revoke all on private.workplace_survey_responses from public, anon, authenticated, service_role;

create table private.complaint_survey_answered (
  complaint_id uuid primary key references public.complaints (id) on delete cascade
);
alter table private.complaint_survey_answered enable row level security;
revoke all on private.complaint_survey_answered from public, anon, authenticated, service_role;

-- Valor de 1 a 5 (ou 0 a 5 com N/A) vindo do formulário; nulo = pulou. Qualquer outra coisa é recusada.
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
$$;
revoke all on function private.survey_item(jsonb, text, integer) from public, anon, authenticated, service_role;

-- Resposta do trabalhador, uma por manifestação. p: form_version, situation, q01..q14, q15, q16, comment.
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
$$;

-- O trabalhador sabe se já respondeu nesta manifestação (para a tela não oferecer de novo). Só a própria manifestação.
create function public.my_survey_answered(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.complaint_survey_answered a
                 join public.complaints c on c.id = a.complaint_id join public.workers w on w.id = c.worker_id
                 where a.complaint_id = p_complaint and w.user_id = auth.uid());
$$;

-- Agregados para a empresa: só trimestres fechados, grupos ativo e ex com 5 ou mais respostas.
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
$$;

-- Comentários aprovados, sem data e em ordem aleatória, só de grupos (trimestre fechado e situação) com 5 ou mais.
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
$$;

-- Revisão dos comentários pela equipe: empresa e mês, nada da manifestação nem da pessoa.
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
$$;

create function public.ops_decide_survey_comment(p_response uuid, p_decision text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_decision not in ('approved', 'rejected') then raise exception 'Decisão inválida.' using errcode = '22023'; end if;
  update private.workplace_survey_responses set comment_status = p_decision
  where id = p_response and comment_status = 'pending';
  if not found then raise exception 'Comentário não encontrado ou já revisado.' using errcode = 'P0002'; end if;
end;
$$;

revoke all on function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text) from public, anon, service_role;
grant execute on function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text) to authenticated;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129140000', 'pesquisa_ambiente_de_trabalho', array[
$s0$-- ADR-0028: pesquisa "Escuta sobre o Ambiente de Trabalho", desvinculada da manifestação e do trabalhador.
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

set local lock_timeout = '5s'$s0$,
$s0$create table private.workplace_survey_responses (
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
)$s0$,
$s0$create index workplace_survey_company_idx on private.workplace_survey_responses (company_id, period_month)$s0$,
$s0$create index workplace_survey_comment_pending_idx on private.workplace_survey_responses (comment_status) where comment_status = 'pending'$s0$,
$s0$alter table private.workplace_survey_responses enable row level security$s0$,
$s0$revoke all on private.workplace_survey_responses from public, anon, authenticated, service_role$s0$,
$s0$create table private.complaint_survey_answered (
  complaint_id uuid primary key references public.complaints (id) on delete cascade
)$s0$,
$s0$alter table private.complaint_survey_answered enable row level security$s0$,
$s0$revoke all on private.complaint_survey_answered from public, anon, authenticated, service_role$s0$,
$s0$-- Valor de 1 a 5 (ou 0 a 5 com N/A) vindo do formulário; nulo = pulou. Qualquer outra coisa é recusada.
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
$$$s0$,
$s0$revoke all on function private.survey_item(jsonb, text, integer) from public, anon, authenticated, service_role$s0$,
$s0$-- Resposta do trabalhador, uma por manifestação. p: form_version, situation, q01..q14, q15, q16, comment.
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
$$$s0$,
$s0$-- O trabalhador sabe se já respondeu nesta manifestação (para a tela não oferecer de novo). Só a própria manifestação.
create function public.my_survey_answered(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.complaint_survey_answered a
                 join public.complaints c on c.id = a.complaint_id join public.workers w on w.id = c.worker_id
                 where a.complaint_id = p_complaint and w.user_id = auth.uid());
$$$s0$,
$s0$-- Agregados para a empresa: só trimestres fechados, grupos ativo e ex com 5 ou mais respostas.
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
$$$s0$,
$s0$-- Comentários aprovados, sem data e em ordem aleatória, só de grupos (trimestre fechado e situação) com 5 ou mais.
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
$$$s0$,
$s0$-- Revisão dos comentários pela equipe: empresa e mês, nada da manifestação nem da pessoa.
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
$$$s0$,
$s0$create function public.ops_decide_survey_comment(p_response uuid, p_decision text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_decision not in ('approved', 'rejected') then raise exception 'Decisão inválida.' using errcode = '22023'; end if;
  update private.workplace_survey_responses set comment_status = p_decision
  where id = p_response and comment_status = 'pending';
  if not found then raise exception 'Comentário não encontrado ou já revisado.' using errcode = 'P0002'; end if;
end;
$$$s0$,
$s0$revoke all on function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text) from public, anon, service_role$s0$,
$s0$grant execute on function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text) to authenticated$s0$
]::text[]);

commit;
