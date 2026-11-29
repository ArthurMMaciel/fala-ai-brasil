-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129210000_tabela_rp_interna.sql. Não editar à mão.
-- Passo 01 de 01. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261129210000.sql (todas as linhas com ok = true).
-- AVISO: antes de ligar a chave, a ai-triage publicada precisa estar nas instruções rp-2026-11-29.2 (15 códigos).
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129210000') then
    raise exception 'A migration 20261129210000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129200000') then
    raise exception 'Falta a 20261129200000 (passo anterior). Nada foi feito.';
  end if;
  if not exists (select 1 from private.platform_admins) then
    raise exception 'Ninguém na equipe (private.platform_admins). Rode o passo 00 antes: sem equipe, as respostas ficariam presas em revisão. Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129210000_tabela_rp_interna.sql (23 instruções) ========
-- Tabela RP interna de 15 códigos, ligada ao Guia MTE 2025 (ADR-0029, revisão de 2026-11-29; modelo aprovado pelo
-- responsável em 2026-11-29, com RP01 sozinho sem reter o caso).
--
-- O que muda:
--   - public.rp_factors passa a ter os 15 códigos da "Tabela de riscos psicossociais" do RH Escuta.Aí (classificação
--     interna das manifestações). Uma manifestação pode ter mais de um fator.
--   - public.mte_factors (nova) guarda os 13 fatores do Guia MTE 2025, p. 7, como estavam em rp_factors (mesmos nomes,
--     consequências, fonte e página).
--   - public.rp_factor_mte (nova) liga cada código interno aos fatores do MTE ('equivalente' ou 'parcial'), para o
--     relatório da NR-1. Subcarga (MTE 9) fica sem código interno: limitação registrada na ADR-0029.
--   - Trava de risco alto em ai_apply_complaint deixa de depender de código: o antigo RP08 ("eventos violentos ou
--     traumáticos") vira a categoria 'evento_traumatico'; categoria de risco informada com "sim" = false também retém.
--   - get_complaint_rp_factors ganha a coluna mte_factors (nomes do MTE ligados ao código).
--
-- Trava: recusa rodar se já houver classificação gravada (os códigos antigos mudariam de significado).
-- Rollback: supabase/tests/rollback/20261129210000_rollback.sql.

set local lock_timeout = '5s';

do $trava_rp$
begin
  if exists (select 1 from public.complaint_ai_classifications)
     or exists (select 1 from public.ai_decisions where cardinality(factor_codes) > 0) then
    raise exception 'Já existe classificação com os códigos RP antigos. Nada foi feito; avise a sessão da IA.';
  end if;
end $trava_rp$;

-- 1) Fatores do Guia MTE 2025 (p. 7), copiados da tabela atual sem reescrita.
create table public.mte_factors (
  position smallint primary key check (position between 1 and 99),
  name text not null,
  possible_consequence text not null,
  source text not null,
  source_page smallint not null,
  guide_version text not null
);
insert into public.mte_factors (position, name, possible_consequence, source, source_page, guide_version)
select position, name, possible_consequence, source, source_page, guide_version from public.rp_factors order by position;
alter table public.mte_factors enable row level security;
revoke all on public.mte_factors from public, anon, authenticated;
grant select on public.mte_factors to authenticated;
create policy mte_factors_read on public.mte_factors for select to authenticated using (true);

-- 2) Tabela interna de 15 códigos.
delete from public.rp_factors;
alter table public.rp_factors
  drop column possible_consequence,
  drop column source_page,
  drop column guide_version,
  add column table_version text not null default 'rh-2026-11-29';
alter table public.rp_factors alter column table_version drop default;
insert into public.rp_factors (code, position, name, source, table_version) values
  ('RP01', 1, 'Assédio moral, sexual e outras formas de violência', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP02', 2, 'Sobrecarga de trabalho', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP03', 3, 'Metas excessivas e pressão por resultados', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP04', 4, 'Jornadas exaustivas', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP05', 5, 'Falta de autonomia no trabalho', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP06', 6, 'Falta de apoio da liderança', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP07', 7, 'Conflitos e deterioração das relações interpessoais', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP08', 8, 'Falta de clareza de papéis e responsabilidades', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP09', 9, 'Falta de reconhecimento e recompensa', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP10', 10, 'Injustiça organizacional', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP11', 11, 'Discriminação', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP12', 12, 'Isolamento e exclusão social', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP13', 13, 'Insegurança relacionada ao trabalho', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP14', 14, 'Gestão inadequada de mudanças organizacionais', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP15', 15, 'Falhas na comunicação organizacional', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29');

-- 3) Ligação ao Guia MTE 2025. 'equivalente': mesmo fator com outro nome; 'parcial': cobre parte do fator do guia.
-- As ligações marcadas "julgamento" na ADR-0029 são nossas e não estão no guia.
create table public.rp_factor_mte (
  rp_code text not null references public.rp_factors (code) on delete cascade,
  mte_position smallint not null references public.mte_factors (position) on delete cascade,
  link text not null check (link in ('equivalente', 'parcial')),
  primary key (rp_code, mte_position)
);
insert into public.rp_factor_mte (rp_code, mte_position, link) values
  ('RP01', 1, 'equivalente'),   -- Assédio de qualquer natureza no trabalho
  ('RP01', 8, 'parcial'),       -- Eventos violentos ou traumáticos
  ('RP02', 10, 'equivalente'),  -- Excesso de demandas (sobrecarga)
  ('RP03', 10, 'parcial'),
  ('RP04', 10, 'parcial'),      -- guia, p. 14: horas extras frequentes tratadas como sobrecarga
  ('RP05', 6, 'equivalente'),   -- Baixo controle/Falta de autonomia
  ('RP06', 5, 'parcial'),       -- Falta de suporte/apoio
  ('RP07', 11, 'equivalente'),  -- Maus relacionamentos
  ('RP08', 3, 'equivalente'),   -- Baixa clareza de papel/função
  ('RP09', 4, 'equivalente'),   -- Baixas recompensas e reconhecimento
  ('RP10', 7, 'equivalente'),   -- Baixa justiça organizacional
  ('RP11', 7, 'parcial'),
  ('RP11', 1, 'parcial'),
  ('RP12', 13, 'parcial'),      -- Trabalho remoto e isolado
  ('RP12', 11, 'parcial'),
  ('RP13', 2, 'parcial'),       -- Má gestão de mudanças organizacionais
  ('RP14', 2, 'equivalente'),
  ('RP15', 12, 'parcial');      -- Trabalho em condições de difícil comunicação
alter table public.rp_factor_mte enable row level security;
revoke all on public.rp_factor_mte from public, anon, authenticated;
grant select on public.rp_factor_mte to authenticated;
create policy rp_factor_mte_read on public.rp_factor_mte for select to authenticated using (true);

-- 4) Classificação: até 15 fatores; risco alto por sinal, não por código.
create or replace function public.ai_apply_complaint(p_job uuid, p_result jsonb, p_meta jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_job private.ai_jobs;
  v_state text; v_min numeric; v_status public.complaint_status;
  v_factors jsonb := '[]'::jsonb; v_codes text[] := '{}'; v_item jsonb;
  v_priority text := p_result ->> 'prioridade';
  v_risk boolean; v_risk_reason text; v_risk_cats text[];
  v_conf numeric; v_scope boolean; v_immediate boolean;
  v_flags text[] := private.ai_text_array(p_meta -> 'local_flags');
  v_outcome text; v_decision uuid := gen_random_uuid();
begin
  v_job := private.ai_job_take(p_job, 'classify_complaint');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;

  -- Validação estrita: qualquer desvio vira erro auditado e o caso fica com a equipe.
  -- "is distinct from": jsonb_typeof de campo ausente é nulo, e nulo num "<>" deixaria passar.
  if jsonb_typeof(p_result) is distinct from 'object'
     or (case when jsonb_typeof(p_result -> 'fatores') = 'array' then jsonb_array_length(p_result -> 'fatores') > 15 else true end)
     or v_priority is null or v_priority not in ('baixa', 'media', 'alta')
     or jsonb_typeof(p_result -> 'risco_alto') is distinct from 'object'
     or jsonb_typeof(p_result -> 'risco_alto' -> 'sim') is distinct from 'boolean'
     or jsonb_typeof(p_result -> 'confianca') is distinct from 'number'
     or jsonb_typeof(p_result -> 'fora_de_escopo') is distinct from 'boolean' then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, automation_state, outcome, error_code,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'classify_complaint', v_job.complaint_id, v_state, 'error', 'invalid_result',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'error';
  end if;
  for v_item in select value from jsonb_array_elements(p_result -> 'fatores') loop
    if jsonb_typeof(v_item) <> 'object' or not exists (select 1 from public.rp_factors f where f.code = v_item ->> 'codigo')
       or (v_item ->> 'codigo') = any (v_codes) then
      continue;  -- código desconhecido ou repetido: descartado (e conta como sinal de baixa qualidade abaixo)
    end if;
    v_codes := v_codes || (v_item ->> 'codigo');
    v_factors := v_factors || jsonb_build_array(jsonb_build_object(
      'code', v_item ->> 'codigo',
      'reported_situation', left(btrim(coalesce(v_item ->> 'situacao_relatada', '')), 600),
      'to_verify', left(btrim(coalesce(v_item ->> 'verificar', '')), 600)));
  end loop;
  if jsonb_array_length(v_factors) <> jsonb_array_length(p_result -> 'fatores') then
    v_flags := v_flags || 'invalid_factor'::text;
  end if;
  v_risk_cats := array(select x from unnest(private.ai_text_array(p_result -> 'risco_alto' -> 'categorias')) x
                       where x in ('ameaca', 'risco_de_vida', 'violencia', 'assedio_sexual', 'autolesao', 'evento_traumatico'));
  -- Risco alto: o modelo diz "sim", OU aponta alguma categoria (mesmo dizendo "não": incoerência conta como risco),
  -- OU a função achou sinal local. Nenhum código RP retém sozinho (decisão de 2026-11-29).
  v_risk := (p_result -> 'risco_alto' ->> 'sim')::boolean or cardinality(v_risk_cats) > 0
            or exists (select 1 from unnest(v_flags) f where f like 'risk_%');
  v_risk_reason := nullif(left(btrim(coalesce(p_result -> 'risco_alto' ->> 'motivo', '')), 500), '');
  v_conf := least(greatest((p_result ->> 'confianca')::numeric, 0), 1);
  v_scope := not (p_result ->> 'fora_de_escopo')::boolean and cardinality(v_codes) > 0;

  select status, immediate_risk into v_status, v_immediate from public.complaints where id = v_job.complaint_id for update;
  -- Risco imediato informado pelo trabalhador vale mais que o modelo; sem resposta, não libera.
  if v_immediate then
    v_risk := true;
    v_flags := v_flags || 'risk_immediate'::text;
  elsif v_immediate is null then
    v_flags := v_flags || 'no_risk_answer'::text;
  end if;
  v_outcome := case
    when v_status is distinct from 'in_review' then 'superseded'
    when v_state = 'off' then 'kept_switched_off'
    when v_risk then 'kept_high_risk'
    when v_state = 'assist' then 'kept_assist'
    when 'no_risk_answer' = any (v_flags) then 'kept_flagged'
    when exists (select 1 from unnest(v_flags) f where f like 'pii_%') then 'kept_flagged'  -- e-mail, telefone, CPF no texto
    when not v_scope then 'kept_out_of_scope'
    when 'invalid_factor' = any (v_flags) or v_conf < v_min then 'kept_low_confidence'
    else 'released' end;

  insert into public.ai_decisions (id, job_id, kind, complaint_id, automation_state, outcome, model_requested, model_returned,
    prompt_version, prompt_sha256, factor_codes, priority, high_risk, risk_categories, local_flags, confidence,
    input_tokens, cached_input_tokens, output_tokens, latency_ms)
  values (v_decision, p_job, 'classify_complaint', v_job.complaint_id, v_state, v_outcome,
    left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40),
    case when p_meta ->> 'prompt_sha256' ~ '^[0-9a-f]{64}$' then p_meta ->> 'prompt_sha256' end,
    v_codes, v_priority, v_risk, v_risk_cats,
    array(select f from unnest(v_flags) f where f ~ '^[a-z0-9_]{1,40}$'), round(v_conf, 2),
    private.ai_int(p_meta -> 'input_tokens'), private.ai_int(p_meta -> 'cached_input_tokens'),
    private.ai_int(p_meta -> 'output_tokens'), private.ai_int(p_meta -> 'latency_ms'));

  if v_status is not null then
    insert into public.complaint_ai_classifications (complaint_id, decision_id, factors, priority, high_risk, high_risk_reason, confidence)
    values (v_job.complaint_id, v_decision, v_factors, v_priority, v_risk,
            coalesce(v_risk_reason, case when v_risk then 'Sinal de risco alto identificado na triagem automática.' end), round(v_conf, 2));
  end if;

  if v_outcome = 'released' then
    -- Mesmo efeito do "Liberar para a empresa" da equipe (ops_decide_complaint), com revisor nulo = IA.
    insert into public.complaint_reviews (complaint_id, reviewer_id, decision, reason)
    values (v_job.complaint_id, null, 'released', 'Liberada automaticamente pela triagem por IA (registro ' || v_decision || ').');
    update public.complaints set status = 'shared' where id = v_job.complaint_id;
    insert into public.complaint_events (complaint_id, status, actor, note)
    values (v_job.complaint_id, 'shared', 'platform', 'Liberada para a empresa após triagem automática.');
  end if;
  return v_outcome;
end;
$$;

-- 5) Empresa: fatores com os nomes do MTE ligados (o retorno muda: drop e create, mesmas permissões).
drop function public.get_complaint_rp_factors(uuid);
create function public.get_complaint_rp_factors(p_id uuid)
returns table (code text, name text, reported_situation text, to_verify text, classified_at timestamptz, mte_factors text[])
language sql stable security definer set search_path = '' as $$
  select f ->> 'code', rp.name, f ->> 'reported_situation', f ->> 'to_verify', k.created_at,
         array(select m.name from public.rp_factor_mte l join public.mte_factors m on m.position = l.mte_position
               where l.rp_code = rp.code order by (l.link = 'equivalente') desc, m.position)
  from public.complaints c
  cross join lateral (select * from public.complaint_ai_classifications x where x.complaint_id = c.id
                      order by x.created_at desc limit 1) k
  cross join lateral jsonb_array_elements(k.factors) f
  join public.rp_factors rp on rp.code = f ->> 'code'
  where c.id = p_id and c.status in ('shared', 'answer_in_review', 'answered', 'closed')
    and (public.is_verified_company_user(c.company_id) or public.is_platform_admin())
  order by rp.position;
$$;
revoke execute on function public.get_complaint_rp_factors(uuid) from public, anon;
grant execute on function public.get_complaint_rp_factors(uuid) to authenticated;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129210000', 'tabela_rp_interna', array[
$s0$-- Tabela RP interna de 15 códigos, ligada ao Guia MTE 2025 (ADR-0029, revisão de 2026-11-29; modelo aprovado pelo
-- responsável em 2026-11-29, com RP01 sozinho sem reter o caso).
--
-- O que muda:
--   - public.rp_factors passa a ter os 15 códigos da "Tabela de riscos psicossociais" do RH Escuta.Aí (classificação
--     interna das manifestações). Uma manifestação pode ter mais de um fator.
--   - public.mte_factors (nova) guarda os 13 fatores do Guia MTE 2025, p. 7, como estavam em rp_factors (mesmos nomes,
--     consequências, fonte e página).
--   - public.rp_factor_mte (nova) liga cada código interno aos fatores do MTE ('equivalente' ou 'parcial'), para o
--     relatório da NR-1. Subcarga (MTE 9) fica sem código interno: limitação registrada na ADR-0029.
--   - Trava de risco alto em ai_apply_complaint deixa de depender de código: o antigo RP08 ("eventos violentos ou
--     traumáticos") vira a categoria 'evento_traumatico'; categoria de risco informada com "sim" = false também retém.
--   - get_complaint_rp_factors ganha a coluna mte_factors (nomes do MTE ligados ao código).
--
-- Trava: recusa rodar se já houver classificação gravada (os códigos antigos mudariam de significado).
-- Rollback: supabase/tests/rollback/20261129210000_rollback.sql.

set local lock_timeout = '5s'$s0$,
$s0$do $trava_rp$
begin
  if exists (select 1 from public.complaint_ai_classifications)
     or exists (select 1 from public.ai_decisions where cardinality(factor_codes) > 0) then
    raise exception 'Já existe classificação com os códigos RP antigos. Nada foi feito; avise a sessão da IA.';
  end if;
end $trava_rp$$s0$,
$s0$-- 1) Fatores do Guia MTE 2025 (p. 7), copiados da tabela atual sem reescrita.
create table public.mte_factors (
  position smallint primary key check (position between 1 and 99),
  name text not null,
  possible_consequence text not null,
  source text not null,
  source_page smallint not null,
  guide_version text not null
)$s0$,
$s0$insert into public.mte_factors (position, name, possible_consequence, source, source_page, guide_version)
select position, name, possible_consequence, source, source_page, guide_version from public.rp_factors order by position$s0$,
$s0$alter table public.mte_factors enable row level security$s0$,
$s0$revoke all on public.mte_factors from public, anon, authenticated$s0$,
$s0$grant select on public.mte_factors to authenticated$s0$,
$s0$create policy mte_factors_read on public.mte_factors for select to authenticated using (true)$s0$,
$s0$-- 2) Tabela interna de 15 códigos.
delete from public.rp_factors$s0$,
$s0$alter table public.rp_factors
  drop column possible_consequence,
  drop column source_page,
  drop column guide_version,
  add column table_version text not null default 'rh-2026-11-29'$s0$,
$s0$alter table public.rp_factors alter column table_version drop default$s0$,
$s0$insert into public.rp_factors (code, position, name, source, table_version) values
  ('RP01', 1, 'Assédio moral, sexual e outras formas de violência', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP02', 2, 'Sobrecarga de trabalho', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP03', 3, 'Metas excessivas e pressão por resultados', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP04', 4, 'Jornadas exaustivas', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP05', 5, 'Falta de autonomia no trabalho', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP06', 6, 'Falta de apoio da liderança', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP07', 7, 'Conflitos e deterioração das relações interpessoais', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP08', 8, 'Falta de clareza de papéis e responsabilidades', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP09', 9, 'Falta de reconhecimento e recompensa', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP10', 10, 'Injustiça organizacional', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP11', 11, 'Discriminação', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP12', 12, 'Isolamento e exclusão social', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP13', 13, 'Insegurança relacionada ao trabalho', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP14', 14, 'Gestão inadequada de mudanças organizacionais', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29'),
  ('RP15', 15, 'Falhas na comunicação organizacional', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29')$s0$,
$s0$-- 3) Ligação ao Guia MTE 2025. 'equivalente': mesmo fator com outro nome; 'parcial': cobre parte do fator do guia.
-- As ligações marcadas "julgamento" na ADR-0029 são nossas e não estão no guia.
create table public.rp_factor_mte (
  rp_code text not null references public.rp_factors (code) on delete cascade,
  mte_position smallint not null references public.mte_factors (position) on delete cascade,
  link text not null check (link in ('equivalente', 'parcial')),
  primary key (rp_code, mte_position)
)$s0$,
$s0$insert into public.rp_factor_mte (rp_code, mte_position, link) values
  ('RP01', 1, 'equivalente'),   -- Assédio de qualquer natureza no trabalho
  ('RP01', 8, 'parcial'),       -- Eventos violentos ou traumáticos
  ('RP02', 10, 'equivalente'),  -- Excesso de demandas (sobrecarga)
  ('RP03', 10, 'parcial'),
  ('RP04', 10, 'parcial'),      -- guia, p. 14: horas extras frequentes tratadas como sobrecarga
  ('RP05', 6, 'equivalente'),   -- Baixo controle/Falta de autonomia
  ('RP06', 5, 'parcial'),       -- Falta de suporte/apoio
  ('RP07', 11, 'equivalente'),  -- Maus relacionamentos
  ('RP08', 3, 'equivalente'),   -- Baixa clareza de papel/função
  ('RP09', 4, 'equivalente'),   -- Baixas recompensas e reconhecimento
  ('RP10', 7, 'equivalente'),   -- Baixa justiça organizacional
  ('RP11', 7, 'parcial'),
  ('RP11', 1, 'parcial'),
  ('RP12', 13, 'parcial'),      -- Trabalho remoto e isolado
  ('RP12', 11, 'parcial'),
  ('RP13', 2, 'parcial'),       -- Má gestão de mudanças organizacionais
  ('RP14', 2, 'equivalente'),
  ('RP15', 12, 'parcial')$s0$,
$s0$-- Trabalho em condições de difícil comunicação
alter table public.rp_factor_mte enable row level security$s0$,
$s0$revoke all on public.rp_factor_mte from public, anon, authenticated$s0$,
$s0$grant select on public.rp_factor_mte to authenticated$s0$,
$s0$create policy rp_factor_mte_read on public.rp_factor_mte for select to authenticated using (true)$s0$,
$s0$-- 4) Classificação: até 15 fatores; risco alto por sinal, não por código.
create or replace function public.ai_apply_complaint(p_job uuid, p_result jsonb, p_meta jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_job private.ai_jobs;
  v_state text; v_min numeric; v_status public.complaint_status;
  v_factors jsonb := '[]'::jsonb; v_codes text[] := '{}'; v_item jsonb;
  v_priority text := p_result ->> 'prioridade';
  v_risk boolean; v_risk_reason text; v_risk_cats text[];
  v_conf numeric; v_scope boolean; v_immediate boolean;
  v_flags text[] := private.ai_text_array(p_meta -> 'local_flags');
  v_outcome text; v_decision uuid := gen_random_uuid();
begin
  v_job := private.ai_job_take(p_job, 'classify_complaint');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;

  -- Validação estrita: qualquer desvio vira erro auditado e o caso fica com a equipe.
  -- "is distinct from": jsonb_typeof de campo ausente é nulo, e nulo num "<>" deixaria passar.
  if jsonb_typeof(p_result) is distinct from 'object'
     or (case when jsonb_typeof(p_result -> 'fatores') = 'array' then jsonb_array_length(p_result -> 'fatores') > 15 else true end)
     or v_priority is null or v_priority not in ('baixa', 'media', 'alta')
     or jsonb_typeof(p_result -> 'risco_alto') is distinct from 'object'
     or jsonb_typeof(p_result -> 'risco_alto' -> 'sim') is distinct from 'boolean'
     or jsonb_typeof(p_result -> 'confianca') is distinct from 'number'
     or jsonb_typeof(p_result -> 'fora_de_escopo') is distinct from 'boolean' then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, automation_state, outcome, error_code,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'classify_complaint', v_job.complaint_id, v_state, 'error', 'invalid_result',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'error';
  end if;
  for v_item in select value from jsonb_array_elements(p_result -> 'fatores') loop
    if jsonb_typeof(v_item) <> 'object' or not exists (select 1 from public.rp_factors f where f.code = v_item ->> 'codigo')
       or (v_item ->> 'codigo') = any (v_codes) then
      continue;  -- código desconhecido ou repetido: descartado (e conta como sinal de baixa qualidade abaixo)
    end if;
    v_codes := v_codes || (v_item ->> 'codigo');
    v_factors := v_factors || jsonb_build_array(jsonb_build_object(
      'code', v_item ->> 'codigo',
      'reported_situation', left(btrim(coalesce(v_item ->> 'situacao_relatada', '')), 600),
      'to_verify', left(btrim(coalesce(v_item ->> 'verificar', '')), 600)));
  end loop;
  if jsonb_array_length(v_factors) <> jsonb_array_length(p_result -> 'fatores') then
    v_flags := v_flags || 'invalid_factor'::text;
  end if;
  v_risk_cats := array(select x from unnest(private.ai_text_array(p_result -> 'risco_alto' -> 'categorias')) x
                       where x in ('ameaca', 'risco_de_vida', 'violencia', 'assedio_sexual', 'autolesao', 'evento_traumatico'));
  -- Risco alto: o modelo diz "sim", OU aponta alguma categoria (mesmo dizendo "não": incoerência conta como risco),
  -- OU a função achou sinal local. Nenhum código RP retém sozinho (decisão de 2026-11-29).
  v_risk := (p_result -> 'risco_alto' ->> 'sim')::boolean or cardinality(v_risk_cats) > 0
            or exists (select 1 from unnest(v_flags) f where f like 'risk_%');
  v_risk_reason := nullif(left(btrim(coalesce(p_result -> 'risco_alto' ->> 'motivo', '')), 500), '');
  v_conf := least(greatest((p_result ->> 'confianca')::numeric, 0), 1);
  v_scope := not (p_result ->> 'fora_de_escopo')::boolean and cardinality(v_codes) > 0;

  select status, immediate_risk into v_status, v_immediate from public.complaints where id = v_job.complaint_id for update;
  -- Risco imediato informado pelo trabalhador vale mais que o modelo; sem resposta, não libera.
  if v_immediate then
    v_risk := true;
    v_flags := v_flags || 'risk_immediate'::text;
  elsif v_immediate is null then
    v_flags := v_flags || 'no_risk_answer'::text;
  end if;
  v_outcome := case
    when v_status is distinct from 'in_review' then 'superseded'
    when v_state = 'off' then 'kept_switched_off'
    when v_risk then 'kept_high_risk'
    when v_state = 'assist' then 'kept_assist'
    when 'no_risk_answer' = any (v_flags) then 'kept_flagged'
    when exists (select 1 from unnest(v_flags) f where f like 'pii_%') then 'kept_flagged'  -- e-mail, telefone, CPF no texto
    when not v_scope then 'kept_out_of_scope'
    when 'invalid_factor' = any (v_flags) or v_conf < v_min then 'kept_low_confidence'
    else 'released' end;

  insert into public.ai_decisions (id, job_id, kind, complaint_id, automation_state, outcome, model_requested, model_returned,
    prompt_version, prompt_sha256, factor_codes, priority, high_risk, risk_categories, local_flags, confidence,
    input_tokens, cached_input_tokens, output_tokens, latency_ms)
  values (v_decision, p_job, 'classify_complaint', v_job.complaint_id, v_state, v_outcome,
    left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40),
    case when p_meta ->> 'prompt_sha256' ~ '^[0-9a-f]{64}$' then p_meta ->> 'prompt_sha256' end,
    v_codes, v_priority, v_risk, v_risk_cats,
    array(select f from unnest(v_flags) f where f ~ '^[a-z0-9_]{1,40}$'), round(v_conf, 2),
    private.ai_int(p_meta -> 'input_tokens'), private.ai_int(p_meta -> 'cached_input_tokens'),
    private.ai_int(p_meta -> 'output_tokens'), private.ai_int(p_meta -> 'latency_ms'));

  if v_status is not null then
    insert into public.complaint_ai_classifications (complaint_id, decision_id, factors, priority, high_risk, high_risk_reason, confidence)
    values (v_job.complaint_id, v_decision, v_factors, v_priority, v_risk,
            coalesce(v_risk_reason, case when v_risk then 'Sinal de risco alto identificado na triagem automática.' end), round(v_conf, 2));
  end if;

  if v_outcome = 'released' then
    -- Mesmo efeito do "Liberar para a empresa" da equipe (ops_decide_complaint), com revisor nulo = IA.
    insert into public.complaint_reviews (complaint_id, reviewer_id, decision, reason)
    values (v_job.complaint_id, null, 'released', 'Liberada automaticamente pela triagem por IA (registro ' || v_decision || ').');
    update public.complaints set status = 'shared' where id = v_job.complaint_id;
    insert into public.complaint_events (complaint_id, status, actor, note)
    values (v_job.complaint_id, 'shared', 'platform', 'Liberada para a empresa após triagem automática.');
  end if;
  return v_outcome;
end;
$$$s0$,
$s0$-- 5) Empresa: fatores com os nomes do MTE ligados (o retorno muda: drop e create, mesmas permissões).
drop function public.get_complaint_rp_factors(uuid)$s0$,
$s0$create function public.get_complaint_rp_factors(p_id uuid)
returns table (code text, name text, reported_situation text, to_verify text, classified_at timestamptz, mte_factors text[])
language sql stable security definer set search_path = '' as $$
  select f ->> 'code', rp.name, f ->> 'reported_situation', f ->> 'to_verify', k.created_at,
         array(select m.name from public.rp_factor_mte l join public.mte_factors m on m.position = l.mte_position
               where l.rp_code = rp.code order by (l.link = 'equivalente') desc, m.position)
  from public.complaints c
  cross join lateral (select * from public.complaint_ai_classifications x where x.complaint_id = c.id
                      order by x.created_at desc limit 1) k
  cross join lateral jsonb_array_elements(k.factors) f
  join public.rp_factors rp on rp.code = f ->> 'code'
  where c.id = p_id and c.status in ('shared', 'answer_in_review', 'answered', 'closed')
    and (public.is_verified_company_user(c.company_id) or public.is_platform_admin())
  order by rp.position;
$$$s0$,
$s0$revoke execute on function public.get_complaint_rp_factors(uuid) from public, anon$s0$,
$s0$grant execute on function public.get_complaint_rp_factors(uuid) to authenticated$s0$
]::text[]);

commit;
