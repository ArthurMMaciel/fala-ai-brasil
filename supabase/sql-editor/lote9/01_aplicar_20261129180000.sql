-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129180000_ia_triagem_automatica.sql. Não editar à mão.
-- Passo 01 de 01. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261129180000.sql (todas as linhas com ok = true).
-- AVISO: a chave da IA nasce desligada; ligar só depois do secret, da função e do agendamento (LEIA-ME do lote 9).
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129180000') then
    raise exception 'A migration 20261129180000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129140000') then
    raise exception 'Falta a 20261129140000 (passo anterior). Nada foi feito.';
  end if;
  if not exists (select 1 from private.platform_admins) then
    raise exception 'Ninguém na equipe (private.platform_admins). Rode o passo 00 antes: sem equipe, as respostas ficariam presas em revisão. Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129180000_ia_triagem_automatica.sql (68 instruções) ========
-- ADR-0029: triagem por IA (OpenAI GPT-4.1) com liberação automática da manifestação e da resposta da empresa.
-- Decisão do responsável em 2026-11-29. NÃO aplicada. Nasce DESLIGADA (ai_settings.automation = 'off'): aplicar esta
-- migration não muda nada para trabalhador, empresa ou equipe até alguém ligar a chave.
--
-- Como funciona:
--   - Fila própria (private.ai_jobs), alimentada por gatilho quando a manifestação entra em revisão (evento in_review)
--     e quando a empresa responde (resposta in_review). Com a chave em 'off', nada entra na fila.
--   - A Edge Function ai-triage (Cron, a cada minuto, x-cron-secret) reserva os trabalhos com ai_claim, chama a OpenAI
--     e devolve o resultado com ai_apply_complaint / ai_apply_response. Falha, timeout ou resposta inválida: ai_fail.
--   - QUEM DECIDE É O BANCO, não a função nem o modelo. ai_apply_* confere tudo de novo e só libera se:
--       manifestação: chave em 'on', caso ainda em revisão, trabalhador respondeu "não" ao risco imediato
--                     (complaints.immediate_risk = false; "sim" nem chega à IA), sem risco alto (modelo, sinais locais da
--                     função e fator RP08), sem e-mail/telefone/CPF no texto, dentro do escopo, ao menos um fator RP conhecido e confiança >= min_confidence;
--       resposta:     chave em 'on', resposta ainda em revisão, caso sem risco alto registrado, adequada, sem
--                     problemas (modelo e sinais locais), descrição de 30 a 1.000 caracteres e confiança >= mínimo.
--     Em qualquer outro caso, nada muda: a manifestação ou a resposta fica na fila da equipe, como hoje.
--   - A resposta reprovada NUNCA volta à empresa automaticamente (ADR-0013): fica em revisão humana.
--   - Auditoria imutável (public.ai_decisions): modelo pedido e devolvido, versão e hash do prompt, desfecho, códigos,
--     prioridade, risco (sim/não e categorias), confiança, tokens, tempo e horário. Sem texto do relato.
--     O conteúdo gerado (situação relatada, verificar, motivo do risco, descrição sugerida) fica em tabelas ligadas à
--     manifestação/resposta e é apagado com ela.
--   - Linguagem: "indícios a verificar", nunca diagnóstico (instruções da função, versionadas no repositório).
--
-- Fonte da tabela de fatores: Guia de informações sobre os Fatores de Riscos Psicossociais Relacionados ao Trabalho,
-- MTE, Brasília, 2025, página 7 ("Listagem exemplificativa"), na ordem do guia. PDF baixado em 2026-11-29 de
-- https://www.gov.br/trabalho-e-emprego/pt-br/acesso-a-informacao/participacao-social/conselhos-e-orgaos-colegiados/comissao-tripartite-partitaria-permanente/normas-regulamentadora/normas-regulamentadoras-vigentes/guia-nr-01-revisado.pdf
-- (sha256 6f713c2b73743516794ec591a7e98daeecbdfc6ca7e19877b682d29b8c21a063). Os nomes e as consequências estão
-- como no guia. Os códigos RP01..RP13 são internos.
--
-- Rollback: supabase/tests/rollback/20261129180000_rollback.sql.

set local lock_timeout = '5s';

-- 1) Fatores RP (dado de referência, versionado). Leitura livre para contas autenticadas.
create table public.rp_factors (
  code text primary key check (code ~ '^RP[0-9]{2}$'),
  position smallint not null unique,
  name text not null,
  possible_consequence text not null,
  source text not null,
  source_page smallint not null,
  guide_version text not null
);
insert into public.rp_factors (code, position, name, possible_consequence, source, source_page, guide_version) values
  ('RP01', 1, 'Assédio de qualquer natureza no trabalho', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP02', 2, 'Má gestão de mudanças organizacionais', 'Transtorno mental; DORT', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP03', 3, 'Baixa clareza de papel/função', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP04', 4, 'Baixas recompensas e reconhecimento', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP05', 5, 'Falta de suporte/apoio no trabalho', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP06', 6, 'Baixo controle no trabalho/Falta de autonomia', 'Transtorno mental; DORT', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP07', 7, 'Baixa justiça organizacional', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP08', 8, 'Eventos violentos ou traumáticos', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP09', 9, 'Baixa demanda no trabalho (subcarga)', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP10', 10, 'Excesso de demandas no trabalho (sobrecarga)', 'Transtorno mental; DORT', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP11', 11, 'Maus relacionamentos no local de trabalho', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP12', 12, 'Trabalho em condições de difícil comunicação', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP13', 13, 'Trabalho remoto e isolado', 'Transtorno mental; Fadiga', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025');
-- Nota: o guia imprime "Más relacionamentos" (concordância do original); aqui "Maus relacionamentos". Ver ADR-0029.
alter table public.rp_factors enable row level security;
revoke all on public.rp_factors from public, anon, authenticated;
grant select on public.rp_factors to authenticated;
create policy rp_factors_read on public.rp_factors for select to authenticated using (true);

-- 2) Chave geral e limite de confiança (linha única). 'off': nada roda. 'assist': a IA classifica e sugere, a equipe
-- decide tudo. 'on': liberação automática com as salvaguardas acima. Começa em 'off'.
create table private.ai_settings (
  id boolean primary key default true check (id),
  automation text not null default 'off' check (automation in ('off', 'assist', 'on')),
  min_confidence numeric(3, 2) not null default 0.70 check (min_confidence between 0.50 and 1.00),
  updated_at timestamptz not null default now(),
  updated_by uuid
);
insert into private.ai_settings (id) values (true);
revoke all on private.ai_settings from public, anon, authenticated;

create table public.ai_automation_log (
  id uuid primary key default gen_random_uuid(),
  previous_state text not null,
  new_state text not null check (new_state in ('off', 'assist', 'on')),
  min_confidence numeric(3, 2) not null,
  reason text not null check (char_length(btrim(reason)) between 10 and 500),
  actor_user_id uuid,  -- nulo: mudança pelo SQL Editor (responsável)
  created_at timestamptz not null default now()
);
alter table public.ai_automation_log enable row level security;
revoke all on public.ai_automation_log from public, anon, authenticated;
create trigger ai_automation_log_immutable before update or delete on public.ai_automation_log
  for each row execute function private.block_trail_change();

-- 3) Fila de trabalhos da IA. Um trabalho por entrada em revisão (manifestação) ou por resposta.
create table private.ai_jobs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('classify_complaint', 'check_response')),
  complaint_id uuid not null references public.complaints (id) on delete cascade,
  response_id uuid references public.company_responses (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'sending', 'done', 'failed', 'skipped')),
  claimed_at timestamptz,
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  check ((kind = 'classify_complaint') = (response_id is null))
);
create unique index ai_jobs_open_complaint_idx on private.ai_jobs (complaint_id)
  where kind = 'classify_complaint' and status in ('pending', 'sending');
create unique index ai_jobs_response_idx on private.ai_jobs (response_id) where response_id is not null;
create index ai_jobs_pending_idx on private.ai_jobs (status, created_at);
revoke all on private.ai_jobs from public, anon, authenticated;

-- 4) Auditoria de cada decisão (imutável, sem texto do relato nem da resposta).
create table public.ai_decisions (
  id uuid primary key default gen_random_uuid(),
  job_id uuid,                  -- nulo: decisão sem chamada à IA (risco imediato informado pelo trabalhador)
  kind text not null check (kind in ('classify_complaint', 'check_response')),
  complaint_id uuid not null,   -- sem FK de propósito: a trilha sobrevive à exclusão do caso, sem conteúdo
  response_id uuid,
  automation_state text not null,
  outcome text not null check (outcome in (
    'released',               -- liberada automaticamente (à empresa ou ao trabalhador)
    'kept_high_risk',         -- risco alto: fica com a equipe
    'kept_low_confidence',    -- confiança abaixo do mínimo
    'kept_out_of_scope',      -- fora do escopo ou sem fator RP
    'kept_flagged',           -- resposta reprovada ou com problema: fica em revisão humana, nada vai à empresa
    'kept_assist',            -- chave em 'assist': só sugestão
    'kept_switched_off',      -- chave desligada entre a reserva e o resultado
    'superseded',             -- a equipe decidiu antes
    'error')),                -- falha, timeout ou resposta inválida da IA
  model_requested text,
  model_returned text,
  prompt_version text,
  prompt_sha256 text check (prompt_sha256 is null or prompt_sha256 ~ '^[0-9a-f]{64}$'),
  factor_codes text[] not null default '{}',
  priority text check (priority is null or priority in ('baixa', 'media', 'alta')),
  high_risk boolean,
  risk_categories text[] not null default '{}',
  issue_codes text[] not null default '{}',
  local_flags text[] not null default '{}',
  confidence numeric(3, 2),
  error_code text check (error_code is null or error_code ~ '^[a-z0-9_]{1,40}$'),
  input_tokens integer,
  cached_input_tokens integer,
  output_tokens integer,
  latency_ms integer,
  created_at timestamptz not null default now()
);
create index ai_decisions_complaint_idx on public.ai_decisions (complaint_id, created_at);
alter table public.ai_decisions enable row level security;
revoke all on public.ai_decisions from public, anon, authenticated;
create trigger ai_decisions_immutable before update or delete on public.ai_decisions
  for each row execute function private.block_trail_change();

-- 5) Conteúdo gerado, apagado junto com o caso.
create table public.complaint_ai_classifications (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints (id) on delete cascade,
  decision_id uuid not null unique,
  factors jsonb not null,           -- [{code, reported_situation, to_verify}]
  priority text not null check (priority in ('baixa', 'media', 'alta')),
  high_risk boolean not null,
  high_risk_reason text check (high_risk_reason is null or char_length(high_risk_reason) <= 500),
  confidence numeric(3, 2) not null,
  created_at timestamptz not null default now()
);
create index complaint_ai_classifications_idx on public.complaint_ai_classifications (complaint_id, created_at desc);
alter table public.complaint_ai_classifications enable row level security;
revoke all on public.complaint_ai_classifications from public, anon, authenticated;

create table public.company_response_ai_checks (
  id uuid primary key default gen_random_uuid(),
  response_id uuid not null references public.company_responses (id) on delete cascade,
  decision_id uuid not null unique,
  adequate boolean not null,
  issue_codes text[] not null default '{}',
  suggested_summary text check (suggested_summary is null or char_length(suggested_summary) <= 1000),
  confidence numeric(3, 2) not null,
  created_at timestamptz not null default now()
);
alter table public.company_response_ai_checks enable row level security;
revoke all on public.company_response_ai_checks from public, anon, authenticated;

-- Quem escreveu a descrição que o trabalhador lê: a equipe ou a IA (o front mostra "descrição automática").
alter table public.company_responses
  add column summary_source text not null default 'team' check (summary_source in ('team', 'ai'));

-- Risco imediato informado pelo trabalhador (decisão do responsável, 2026-11-29): "Existe risco imediato à sua
-- segurança ou à de alguém?". Nulo = não respondido (casos antigos e front antigo). Só "não" (false) permite
-- triagem automática; "sim" segura o caso para a equipe, sem chamar a IA; sem resposta, o caso também fica com a equipe.
alter table public.complaints add column immediate_risk boolean;

-- 6) Gatilhos que alimentam a fila (só com a chave em 'assist' ou 'on').
create function private.ai_enabled()
returns boolean language sql stable security definer set search_path = '' as $$
  select automation <> 'off' from private.ai_settings where id;
$$;
revoke all on function private.ai_enabled() from public, anon, authenticated;

create function private.ai_enqueue_complaint()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'in_review' and private.ai_enabled() then
    insert into private.ai_jobs (kind, complaint_id) values ('classify_complaint', new.complaint_id)
    on conflict do nothing;
  end if;
  return new;
end;
$$;
revoke all on function private.ai_enqueue_complaint() from public, anon, authenticated;
create trigger complaint_events_ai_enqueue after insert on public.complaint_events
  for each row execute function private.ai_enqueue_complaint();

create function private.ai_enqueue_response()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.review_status = 'in_review' and private.ai_enabled() then
    insert into private.ai_jobs (kind, complaint_id, response_id) values ('check_response', new.complaint_id, new.id)
    on conflict do nothing;
  end if;
  return new;
end;
$$;
revoke all on function private.ai_enqueue_response() from public, anon, authenticated;
create trigger company_responses_ai_enqueue after insert on public.company_responses
  for each row execute function private.ai_enqueue_response();

-- 7) Interface da Edge Function (só service_role).
-- Reserva trabalhos e devolve o mínimo para a IA: texto que a empresa lê (ou lerá), período e recorrência; na
-- resposta, também o texto da empresa. Nunca nome, e-mail, CPF, empresa, CNPJ, protocolo ou ids além do job.
create function public.ai_claim(p_limit integer default 5)
returns table (job_id uuid, kind text, shared_text text, incident_period text, recurrence text, response_text text,
               automation text)
language plpgsql security definer set search_path = '' as $$
declare v_state text; v_ids uuid[];
begin
  select s.automation into v_state from private.ai_settings s where s.id;
  -- Reserva perdida (função caiu no meio): o caso fica com a equipe, sem nova tentativa (salvaguarda c).
  with lost as (
    update private.ai_jobs j set status = 'failed', finished_at = now()
    where j.status = 'sending' and j.claimed_at < now() - interval '10 minutes'
    returning j.id, j.kind, j.complaint_id, j.response_id
  )
  insert into public.ai_decisions (job_id, kind, complaint_id, response_id, automation_state, outcome, error_code)
  select l.id, l.kind, l.complaint_id, l.response_id, v_state, 'error', 'stale' from lost l;

  if v_state = 'off' then
    update private.ai_jobs set status = 'skipped', finished_at = now() where status = 'pending';
    return;
  end if;
  -- Caso que a equipe já decidiu antes de a fila andar: não gasta chamada.
  update private.ai_jobs j set status = 'skipped', finished_at = now()
  where j.status = 'pending' and (
    (j.kind = 'classify_complaint' and not exists (select 1 from public.complaints c where c.id = j.complaint_id and c.status = 'in_review'))
    or (j.kind = 'check_response' and not exists (select 1 from public.company_responses r where r.id = j.response_id and r.review_status = 'in_review'))
    or (j.kind = 'classify_complaint' and exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk)));

  -- Sem resposta sobre risco imediato em 15 minutos: não classifica, fica com a equipe (auditado).
  with no_answer as (
    update private.ai_jobs j set status = 'skipped', finished_at = now()
    where j.status = 'pending' and j.kind = 'classify_complaint' and j.created_at < now() - interval '15 minutes'
      and exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk is null)
    returning j.id, j.complaint_id
  )
  insert into public.ai_decisions (job_id, kind, complaint_id, automation_state, outcome, local_flags)
  select n.id, 'classify_complaint', n.complaint_id, v_state, 'kept_flagged', '{no_risk_answer}' from no_answer n;

  -- Só classifica caso com "não" explícito ao risco imediato; sem resposta ainda, espera.
  select array_agg(s.id) into v_ids from (
    select j.id from private.ai_jobs j where j.status = 'pending'
      and (j.kind <> 'classify_complaint'
           or exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk = false))
    order by j.created_at limit greatest(1, least(coalesce(p_limit, 5), 20))
    for update skip locked
  ) s;
  if v_ids is null then return; end if;
  update private.ai_jobs set status = 'sending', claimed_at = now() where id = any (v_ids);

  return query
  select j.id, j.kind, sv.shared_content, c.incident_period, c.recurrence,
         case when j.kind = 'check_response' then r.content end, v_state
  from private.ai_jobs j
  join public.complaints c on c.id = j.complaint_id
  join public.complaint_shared_versions sv on sv.complaint_id = c.id
  left join public.company_responses r on r.id = j.response_id
  where j.id = any (v_ids)
  order by j.created_at;
end;
$$;

-- Validação comum do metadado da chamada (p_meta): model_requested, model_returned, prompt_version, prompt_sha256,
-- local_flags[], input_tokens, cached_input_tokens, output_tokens, latency_ms.
create function private.ai_job_take(p_job uuid, p_kind text)
returns private.ai_jobs language plpgsql security definer set search_path = '' as $$
declare v_job private.ai_jobs;
begin
  select * into v_job from private.ai_jobs where id = p_job for update;
  if v_job.id is null or v_job.kind <> p_kind then raise exception 'Trabalho não encontrado.' using errcode = 'P0001'; end if;
  if v_job.status <> 'sending' then raise exception 'Trabalho fora de reserva.' using errcode = 'P0001'; end if;
  update private.ai_jobs set status = 'done', finished_at = now() where id = p_job;
  return v_job;
end;
$$;
revoke all on function private.ai_job_take(uuid, text) from public, anon, authenticated;

create function private.ai_text_array(p jsonb)
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array(select jsonb_array_elements_text(case when jsonb_typeof(p) = 'array' then p else '[]'::jsonb end)), '{}');
$$;
revoke all on function private.ai_text_array(jsonb) from public, anon, authenticated;

create function private.ai_int(p jsonb)
returns integer language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p) = 'number' and (p::text)::numeric between 0 and 10000000 then (p::text)::numeric::integer end;
$$;
revoke all on function private.ai_int(jsonb) from public, anon, authenticated;

-- Manifestação classificada. p_result segue o esquema "classificacao_rp" da função (nomes em português).
create function public.ai_apply_complaint(p_job uuid, p_result jsonb, p_meta jsonb)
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
     or (case when jsonb_typeof(p_result -> 'fatores') = 'array' then jsonb_array_length(p_result -> 'fatores') > 13 else true end)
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
  v_risk := (p_result -> 'risco_alto' ->> 'sim')::boolean or 'RP08' = any (v_codes)
            or exists (select 1 from unnest(v_flags) f where f like 'risk_%');
  v_risk_reason := nullif(left(btrim(coalesce(p_result -> 'risco_alto' ->> 'motivo', '')), 500), '');
  v_risk_cats := array(select x from unnest(private.ai_text_array(p_result -> 'risco_alto' -> 'categorias')) x
                       where x in ('ameaca', 'risco_de_vida', 'violencia', 'assedio_sexual', 'autolesao'));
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

-- Resposta da empresa conferida. p_result segue o esquema "conferencia_resposta" da função.
create function public.ai_apply_response(p_job uuid, p_result jsonb, p_meta jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_job private.ai_jobs;
  v_state text; v_min numeric; v_review text;
  v_ok boolean; v_issues text[]; v_summary text; v_conf numeric;
  v_flags text[] := private.ai_text_array(p_meta -> 'local_flags');
  v_case_risk boolean;
  v_outcome text; v_decision uuid := gen_random_uuid();
begin
  v_job := private.ai_job_take(p_job, 'check_response');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;

  if jsonb_typeof(p_result) is distinct from 'object'
     or jsonb_typeof(p_result -> 'adequada') is distinct from 'boolean'
     or jsonb_typeof(p_result -> 'problemas') is distinct from 'array'
     or jsonb_typeof(p_result -> 'descricao_para_trabalhador') is distinct from 'string'
     or jsonb_typeof(p_result -> 'confianca') is distinct from 'number' then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, response_id, automation_state, outcome, error_code,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'check_response', v_job.complaint_id, v_job.response_id, v_state, 'error', 'invalid_result',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'error';
  end if;
  v_ok := (p_result ->> 'adequada')::boolean;
  v_issues := array(select x from unnest(private.ai_text_array(p_result -> 'problemas')) x
                    where x in ('retaliacao', 'pressao_ao_trabalhador', 'tentativa_de_identificar', 'dados_pessoais',
                                'linguagem_ofensiva', 'sem_relacao_com_o_relato'));
  -- Código fora da lista conta como problema (a resposta fica em revisão humana).
  if cardinality(v_issues) <> cardinality(private.ai_text_array(p_result -> 'problemas')) then
    v_flags := v_flags || 'invalid_issue'::text;
  end if;
  v_summary := nullif(btrim(p_result ->> 'descricao_para_trabalhador'), '');
  v_conf := least(greatest((p_result ->> 'confianca')::numeric, 0), 1);
  -- Caso com risco alto registrado em qualquer classificação: a resposta nunca sai sozinha.
  v_case_risk := exists (select 1 from public.complaint_ai_classifications k where k.complaint_id = v_job.complaint_id and k.high_risk)
                 or exists (select 1 from public.complaints c where c.id = v_job.complaint_id and c.immediate_risk);

  select review_status into v_review from public.company_responses where id = v_job.response_id for update;
  perform 1 from public.complaints where id = v_job.complaint_id for update;
  v_outcome := case
    when v_review is distinct from 'in_review' then 'superseded'
    when v_state = 'off' then 'kept_switched_off'
    when v_case_risk then 'kept_high_risk'
    when v_state = 'assist' then 'kept_assist'
    when not v_ok or cardinality(v_issues) > 0 or cardinality(v_flags) > 0 then 'kept_flagged'
    when v_summary is null or char_length(v_summary) not between 30 and 1000 or v_conf < v_min then 'kept_low_confidence'
    else 'released' end;

  insert into public.ai_decisions (id, job_id, kind, complaint_id, response_id, automation_state, outcome, model_requested,
    model_returned, prompt_version, prompt_sha256, issue_codes, local_flags, confidence, high_risk,
    input_tokens, cached_input_tokens, output_tokens, latency_ms)
  values (v_decision, p_job, 'check_response', v_job.complaint_id, v_job.response_id, v_state, v_outcome,
    left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40),
    case when p_meta ->> 'prompt_sha256' ~ '^[0-9a-f]{64}$' then p_meta ->> 'prompt_sha256' end,
    v_issues, array(select f from unnest(v_flags) f where f ~ '^[a-z0-9_]{1,40}$'), round(v_conf, 2), v_case_risk,
    private.ai_int(p_meta -> 'input_tokens'), private.ai_int(p_meta -> 'cached_input_tokens'),
    private.ai_int(p_meta -> 'output_tokens'), private.ai_int(p_meta -> 'latency_ms'));

  if v_review is not null then
    insert into public.company_response_ai_checks (response_id, decision_id, adequate, issue_codes, suggested_summary, confidence)
    values (v_job.response_id, v_decision, v_ok, v_issues, left(v_summary, 1000), round(v_conf, 2));
  end if;

  if v_outcome = 'released' then
    -- Mesmo efeito do "liberar" de ops_decide_response, com revisor nulo = IA. Reprovada: nada muda (ADR-0013).
    update public.company_responses set review_status = 'released', worker_summary = v_summary, released_at = now(),
                                        summary_source = 'ai'
    where id = v_job.response_id;
    insert into public.company_response_reviews (response_id, reviewer_id, decision, worker_summary)
    values (v_job.response_id, null, 'released', v_summary);
    update public.complaints set status = 'answered' where id = v_job.complaint_id;
    insert into public.complaint_events (complaint_id, status, actor, note)
    values (v_job.complaint_id, 'answered', 'platform', 'Resposta da empresa conferida automaticamente e liberada ao trabalhador.');
  end if;
  return v_outcome;
end;
$$;

-- Falha, timeout ou resposta ilegível da OpenAI: o caso fica com a equipe (salvaguarda c). Sem nova tentativa.
create function public.ai_fail(p_job uuid, p_error_code text, p_meta jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_job private.ai_jobs; v_state text;
begin
  select * into v_job from private.ai_jobs where id = p_job for update;
  if v_job.id is null or v_job.status <> 'sending' then return; end if;
  update private.ai_jobs set status = 'failed', finished_at = now() where id = p_job;
  select automation into v_state from private.ai_settings where id;
  insert into public.ai_decisions (job_id, kind, complaint_id, response_id, automation_state, outcome, error_code,
                                   model_requested, prompt_version, latency_ms)
  values (p_job, v_job.kind, v_job.complaint_id, v_job.response_id, v_state, 'error',
          case when p_error_code ~ '^[a-z0-9_]{1,40}$' then p_error_code else 'unknown' end,
          left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'prompt_version', 40), private.ai_int(p_meta -> 'latency_ms'));
end;
$$;

revoke all on function public.ai_claim(integer), public.ai_apply_complaint(uuid, jsonb, jsonb),
  public.ai_apply_response(uuid, jsonb, jsonb), public.ai_fail(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.ai_claim(integer), public.ai_apply_complaint(uuid, jsonb, jsonb),
  public.ai_apply_response(uuid, jsonb, jsonb), public.ai_fail(uuid, text, jsonb) to service_role;

-- 7b) Modo público da chave, para os textos do site acompanharem a automação (decisão do responsável, 2026-11-29).
-- Devolve só 'off', 'assist' ou 'on': sem limite de confiança, sem quem mudou, sem data. Mesmo padrão de pilot_state().
create function public.ai_automation_mode()
returns text language sql stable security definer set search_path = '' as $$
  select automation from private.ai_settings where id;
$$;
revoke execute on function public.ai_automation_mode() from public;
grant execute on function public.ai_automation_mode() to anon, authenticated;

-- 8) Equipe: chave, fila do que a IA reteve e trilha.
create function public.ops_ai_settings()
returns table (automation text, min_confidence numeric, updated_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query select s.automation, s.min_confidence, s.updated_at from private.ai_settings s where s.id;
end;
$$;

create function public.ops_set_ai_automation(p_state text, p_reason text, p_min_confidence numeric default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_prev text; v_min numeric; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_state not in ('off', 'assist', 'on') then raise exception 'Estado inválido.' using errcode = 'P0001'; end if;
  if char_length(v_reason) not between 10 and 500 then raise exception 'Informe o motivo (10 a 500 caracteres).' using errcode = 'P0001'; end if;
  if p_min_confidence is not null and p_min_confidence not between 0.50 and 1.00 then
    raise exception 'Confiança mínima entre 0,50 e 1,00.' using errcode = 'P0001';
  end if;
  select automation, min_confidence into v_prev, v_min from private.ai_settings where id for update;
  v_min := coalesce(p_min_confidence, v_min);
  update private.ai_settings set automation = p_state, min_confidence = v_min, updated_at = now(), updated_by = auth.uid() where id;
  insert into public.ai_automation_log (previous_state, new_state, min_confidence, reason, actor_user_id)
  values (v_prev, p_state, v_min, v_reason, auth.uid());
end;
$$;

-- Casos em revisão com o resultado mais recente da IA (prioridade, risco, fatores). Sem identidade do trabalhador.
create function public.ops_ai_triage(p_complaint uuid)
returns table (decision_id uuid, created_at timestamptz, outcome text, model_returned text, prompt_version text,
               priority text, high_risk boolean, high_risk_reason text, risk_categories text[], confidence numeric,
               factors jsonb, error_code text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select d.id, d.created_at, d.outcome, d.model_returned, d.prompt_version, d.priority, d.high_risk, k.high_risk_reason,
         d.risk_categories, d.confidence,
         (select coalesce(jsonb_agg(f || jsonb_build_object('name', rp.name) order by rp.position), '[]'::jsonb)
            from jsonb_array_elements(k.factors) f join public.rp_factors rp on rp.code = f ->> 'code'),
         d.error_code
  from public.ai_decisions d
  left join public.complaint_ai_classifications k on k.decision_id = d.id
  where d.complaint_id = p_complaint and d.kind = 'classify_complaint'
  order by d.created_at desc;
end;
$$;

-- Fila: o que a IA deixou para a equipe (última decisão de cada caso ainda pendente).
create function public.ops_ai_queue()
returns table (kind text, complaint_id uuid, response_id uuid, protocol text, outcome text, priority text, high_risk boolean,
               immediate_risk boolean, risk_categories text[], issue_codes text[], local_flags text[], confidence numeric,
               error_code text, decided_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select d.kind, d.complaint_id, d.response_id, c.protocol, d.outcome, d.priority, d.high_risk, c.immediate_risk,
         d.risk_categories, d.issue_codes, d.local_flags, d.confidence, d.error_code, d.created_at
  from (select distinct on (x.complaint_id, x.kind, x.response_id) x.* from public.ai_decisions x
        order by x.complaint_id, x.kind, x.response_id, x.created_at desc) d
  join public.complaints c on c.id = d.complaint_id
  where d.outcome <> 'released' and d.outcome <> 'superseded'
    and ((d.kind = 'classify_complaint' and c.status = 'in_review')
      or (d.kind = 'check_response' and exists (select 1 from public.company_responses r
                                                 where r.id = d.response_id and r.review_status = 'in_review')))
  order by c.immediate_risk desc nulls last, d.high_risk desc nulls last, case d.priority when 'alta' then 0 when 'media' then 1 else 2 end, d.created_at;
end;
$$;

create function public.ops_ai_response_check(p_response uuid)
returns table (decision_id uuid, created_at timestamptz, outcome text, adequate boolean, issue_codes text[],
               suggested_summary text, confidence numeric, error_code text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select d.id, d.created_at, d.outcome, k.adequate, d.issue_codes, k.suggested_summary, d.confidence, d.error_code
  from public.ai_decisions d left join public.company_response_ai_checks k on k.decision_id = d.id
  where d.response_id = p_response order by d.created_at desc;
end;
$$;

create function public.ops_ai_automation_log()
returns table (previous_state text, new_state text, min_confidence numeric, reason text, actor_user_id uuid, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query select l.previous_state, l.new_state, l.min_confidence, l.reason, l.actor_user_id, l.created_at
               from public.ai_automation_log l order by l.created_at desc;
end;
$$;

-- 8b) Trabalhador: resposta à pergunta de risco imediato, logo depois de enviar (create_complaint não muda).
-- Idempotente; "não" pode virar "sim" a qualquer momento; "sim" nunca volta a "não" por aqui (só com a equipe).
-- "Sim": nada vai à IA, o trabalho pendente é descartado e a equipe vê o caso no topo da fila (ops_ai_queue).
create function public.set_complaint_immediate_risk(p_id uuid, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_current boolean; v_owner boolean; v_status public.complaint_status; v_state text;
begin
  if p_risk is null then raise exception 'Responda sim ou não.' using errcode = 'P0001'; end if;
  select c.immediate_risk, c.status, exists (select 1 from public.workers w where w.id = c.worker_id and w.user_id = auth.uid())
    into v_current, v_status, v_owner
  from public.complaints c where c.id = p_id for update;
  if not coalesce(v_owner, false) then raise exception 'Manifestação não encontrada.' using errcode = 'P0001'; end if;
  if v_current is not distinct from p_risk then return; end if;
  if v_current and not p_risk then
    raise exception 'A resposta "sim" sobre risco imediato não pode ser trocada aqui. Fale com a equipe.' using errcode = 'P0001';
  end if;
  update public.complaints set immediate_risk = p_risk where id = p_id;
  if p_risk then
    update private.ai_jobs set status = 'skipped', finished_at = now()
    where complaint_id = p_id and kind = 'classify_complaint' and status = 'pending';
    select automation into v_state from private.ai_settings where id;
    insert into public.ai_decisions (job_id, kind, complaint_id, automation_state, outcome, high_risk, risk_categories, local_flags)
    values (null, 'classify_complaint', p_id, v_state, 'kept_high_risk', true, '{}', '{risk_immediate}');
  end if;
end;
$$;
revoke execute on function public.set_complaint_immediate_risk(uuid, boolean) from public, anon;
grant execute on function public.set_complaint_immediate_risk(uuid, boolean) to authenticated;

-- 9) Empresa: fatores RP da manifestação liberada (indícios a verificar). Sem risco, motivo, confiança nem prioridade.
-- Só a classificação mais recente, só para representante verificado e só depois da liberação.
create function public.get_complaint_rp_factors(p_id uuid)
returns table (code text, name text, reported_situation text, to_verify text, classified_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select f ->> 'code', rp.name, f ->> 'reported_situation', f ->> 'to_verify', k.created_at
  from public.complaints c
  cross join lateral (select * from public.complaint_ai_classifications x where x.complaint_id = c.id
                      order by x.created_at desc limit 1) k
  cross join lateral jsonb_array_elements(k.factors) f
  join public.rp_factors rp on rp.code = f ->> 'code'
  where c.id = p_id and c.status in ('shared', 'answer_in_review', 'answered', 'closed')
    and (public.is_verified_company_user(c.company_id) or public.is_platform_admin())
  order by rp.position;
$$;

revoke execute on function public.ops_ai_settings(), public.ops_set_ai_automation(text, text, numeric),
  public.ops_ai_triage(uuid), public.ops_ai_queue(), public.ops_ai_response_check(uuid), public.ops_ai_automation_log(),
  public.get_complaint_rp_factors(uuid) from public, anon;
grant execute on function public.ops_ai_settings(), public.ops_set_ai_automation(text, text, numeric),
  public.ops_ai_triage(uuid), public.ops_ai_queue(), public.ops_ai_response_check(uuid), public.ops_ai_automation_log(),
  public.get_complaint_rp_factors(uuid) to authenticated;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129180000', 'ia_triagem_automatica', array[
$s0$-- ADR-0029: triagem por IA (OpenAI GPT-4.1) com liberação automática da manifestação e da resposta da empresa.
-- Decisão do responsável em 2026-11-29. NÃO aplicada. Nasce DESLIGADA (ai_settings.automation = 'off'): aplicar esta
-- migration não muda nada para trabalhador, empresa ou equipe até alguém ligar a chave.
--
-- Como funciona:
--   - Fila própria (private.ai_jobs), alimentada por gatilho quando a manifestação entra em revisão (evento in_review)
--     e quando a empresa responde (resposta in_review). Com a chave em 'off', nada entra na fila.
--   - A Edge Function ai-triage (Cron, a cada minuto, x-cron-secret) reserva os trabalhos com ai_claim, chama a OpenAI
--     e devolve o resultado com ai_apply_complaint / ai_apply_response. Falha, timeout ou resposta inválida: ai_fail.
--   - QUEM DECIDE É O BANCO, não a função nem o modelo. ai_apply_* confere tudo de novo e só libera se:
--       manifestação: chave em 'on', caso ainda em revisão, trabalhador respondeu "não" ao risco imediato
--                     (complaints.immediate_risk = false; "sim" nem chega à IA), sem risco alto (modelo, sinais locais da
--                     função e fator RP08), sem e-mail/telefone/CPF no texto, dentro do escopo, ao menos um fator RP conhecido e confiança >= min_confidence;
--       resposta:     chave em 'on', resposta ainda em revisão, caso sem risco alto registrado, adequada, sem
--                     problemas (modelo e sinais locais), descrição de 30 a 1.000 caracteres e confiança >= mínimo.
--     Em qualquer outro caso, nada muda: a manifestação ou a resposta fica na fila da equipe, como hoje.
--   - A resposta reprovada NUNCA volta à empresa automaticamente (ADR-0013): fica em revisão humana.
--   - Auditoria imutável (public.ai_decisions): modelo pedido e devolvido, versão e hash do prompt, desfecho, códigos,
--     prioridade, risco (sim/não e categorias), confiança, tokens, tempo e horário. Sem texto do relato.
--     O conteúdo gerado (situação relatada, verificar, motivo do risco, descrição sugerida) fica em tabelas ligadas à
--     manifestação/resposta e é apagado com ela.
--   - Linguagem: "indícios a verificar", nunca diagnóstico (instruções da função, versionadas no repositório).
--
-- Fonte da tabela de fatores: Guia de informações sobre os Fatores de Riscos Psicossociais Relacionados ao Trabalho,
-- MTE, Brasília, 2025, página 7 ("Listagem exemplificativa"), na ordem do guia. PDF baixado em 2026-11-29 de
-- https://www.gov.br/trabalho-e-emprego/pt-br/acesso-a-informacao/participacao-social/conselhos-e-orgaos-colegiados/comissao-tripartite-partitaria-permanente/normas-regulamentadora/normas-regulamentadoras-vigentes/guia-nr-01-revisado.pdf
-- (sha256 6f713c2b73743516794ec591a7e98daeecbdfc6ca7e19877b682d29b8c21a063). Os nomes e as consequências estão
-- como no guia. Os códigos RP01..RP13 são internos.
--
-- Rollback: supabase/tests/rollback/20261129180000_rollback.sql.

set local lock_timeout = '5s'$s0$,
$s0$-- 1) Fatores RP (dado de referência, versionado). Leitura livre para contas autenticadas.
create table public.rp_factors (
  code text primary key check (code ~ '^RP[0-9]{2}$'),
  position smallint not null unique,
  name text not null,
  possible_consequence text not null,
  source text not null,
  source_page smallint not null,
  guide_version text not null
)$s0$,
$s0$insert into public.rp_factors (code, position, name, possible_consequence, source, source_page, guide_version) values
  ('RP01', 1, 'Assédio de qualquer natureza no trabalho', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP02', 2, 'Má gestão de mudanças organizacionais', 'Transtorno mental; DORT', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP03', 3, 'Baixa clareza de papel/função', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP04', 4, 'Baixas recompensas e reconhecimento', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP05', 5, 'Falta de suporte/apoio no trabalho', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP06', 6, 'Baixo controle no trabalho/Falta de autonomia', 'Transtorno mental; DORT', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP07', 7, 'Baixa justiça organizacional', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP08', 8, 'Eventos violentos ou traumáticos', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP09', 9, 'Baixa demanda no trabalho (subcarga)', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP10', 10, 'Excesso de demandas no trabalho (sobrecarga)', 'Transtorno mental; DORT', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP11', 11, 'Maus relacionamentos no local de trabalho', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP12', 12, 'Trabalho em condições de difícil comunicação', 'Transtorno mental', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025'),
  ('RP13', 13, 'Trabalho remoto e isolado', 'Transtorno mental; Fadiga', 'MTE, Guia de Fatores de Riscos Psicossociais (2025)', 7, 'mte-2025')$s0$,
$s0$-- Nota: o guia imprime "Más relacionamentos" (concordância do original); aqui "Maus relacionamentos". Ver ADR-0029.
alter table public.rp_factors enable row level security$s0$,
$s0$revoke all on public.rp_factors from public, anon, authenticated$s0$,
$s0$grant select on public.rp_factors to authenticated$s0$,
$s0$create policy rp_factors_read on public.rp_factors for select to authenticated using (true)$s0$,
$s0$-- 2) Chave geral e limite de confiança (linha única). 'off': nada roda. 'assist': a IA classifica e sugere, a equipe
-- decide tudo. 'on': liberação automática com as salvaguardas acima. Começa em 'off'.
create table private.ai_settings (
  id boolean primary key default true check (id),
  automation text not null default 'off' check (automation in ('off', 'assist', 'on')),
  min_confidence numeric(3, 2) not null default 0.70 check (min_confidence between 0.50 and 1.00),
  updated_at timestamptz not null default now(),
  updated_by uuid
)$s0$,
$s0$insert into private.ai_settings (id) values (true)$s0$,
$s0$revoke all on private.ai_settings from public, anon, authenticated$s0$,
$s0$create table public.ai_automation_log (
  id uuid primary key default gen_random_uuid(),
  previous_state text not null,
  new_state text not null check (new_state in ('off', 'assist', 'on')),
  min_confidence numeric(3, 2) not null,
  reason text not null check (char_length(btrim(reason)) between 10 and 500),
  actor_user_id uuid,  -- nulo: mudança pelo SQL Editor (responsável)
  created_at timestamptz not null default now()
)$s0$,
$s0$alter table public.ai_automation_log enable row level security$s0$,
$s0$revoke all on public.ai_automation_log from public, anon, authenticated$s0$,
$s0$create trigger ai_automation_log_immutable before update or delete on public.ai_automation_log
  for each row execute function private.block_trail_change()$s0$,
$s0$-- 3) Fila de trabalhos da IA. Um trabalho por entrada em revisão (manifestação) ou por resposta.
create table private.ai_jobs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('classify_complaint', 'check_response')),
  complaint_id uuid not null references public.complaints (id) on delete cascade,
  response_id uuid references public.company_responses (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'sending', 'done', 'failed', 'skipped')),
  claimed_at timestamptz,
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  check ((kind = 'classify_complaint') = (response_id is null))
)$s0$,
$s0$create unique index ai_jobs_open_complaint_idx on private.ai_jobs (complaint_id)
  where kind = 'classify_complaint' and status in ('pending', 'sending')$s0$,
$s0$create unique index ai_jobs_response_idx on private.ai_jobs (response_id) where response_id is not null$s0$,
$s0$create index ai_jobs_pending_idx on private.ai_jobs (status, created_at)$s0$,
$s0$revoke all on private.ai_jobs from public, anon, authenticated$s0$,
$s0$-- 4) Auditoria de cada decisão (imutável, sem texto do relato nem da resposta).
create table public.ai_decisions (
  id uuid primary key default gen_random_uuid(),
  job_id uuid,                  -- nulo: decisão sem chamada à IA (risco imediato informado pelo trabalhador)
  kind text not null check (kind in ('classify_complaint', 'check_response')),
  complaint_id uuid not null,   -- sem FK de propósito: a trilha sobrevive à exclusão do caso, sem conteúdo
  response_id uuid,
  automation_state text not null,
  outcome text not null check (outcome in (
    'released',               -- liberada automaticamente (à empresa ou ao trabalhador)
    'kept_high_risk',         -- risco alto: fica com a equipe
    'kept_low_confidence',    -- confiança abaixo do mínimo
    'kept_out_of_scope',      -- fora do escopo ou sem fator RP
    'kept_flagged',           -- resposta reprovada ou com problema: fica em revisão humana, nada vai à empresa
    'kept_assist',            -- chave em 'assist': só sugestão
    'kept_switched_off',      -- chave desligada entre a reserva e o resultado
    'superseded',             -- a equipe decidiu antes
    'error')),                -- falha, timeout ou resposta inválida da IA
  model_requested text,
  model_returned text,
  prompt_version text,
  prompt_sha256 text check (prompt_sha256 is null or prompt_sha256 ~ '^[0-9a-f]{64}$'),
  factor_codes text[] not null default '{}',
  priority text check (priority is null or priority in ('baixa', 'media', 'alta')),
  high_risk boolean,
  risk_categories text[] not null default '{}',
  issue_codes text[] not null default '{}',
  local_flags text[] not null default '{}',
  confidence numeric(3, 2),
  error_code text check (error_code is null or error_code ~ '^[a-z0-9_]{1,40}$'),
  input_tokens integer,
  cached_input_tokens integer,
  output_tokens integer,
  latency_ms integer,
  created_at timestamptz not null default now()
)$s0$,
$s0$create index ai_decisions_complaint_idx on public.ai_decisions (complaint_id, created_at)$s0$,
$s0$alter table public.ai_decisions enable row level security$s0$,
$s0$revoke all on public.ai_decisions from public, anon, authenticated$s0$,
$s0$create trigger ai_decisions_immutable before update or delete on public.ai_decisions
  for each row execute function private.block_trail_change()$s0$,
$s0$-- 5) Conteúdo gerado, apagado junto com o caso.
create table public.complaint_ai_classifications (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints (id) on delete cascade,
  decision_id uuid not null unique,
  factors jsonb not null,           -- [{code, reported_situation, to_verify}]
  priority text not null check (priority in ('baixa', 'media', 'alta')),
  high_risk boolean not null,
  high_risk_reason text check (high_risk_reason is null or char_length(high_risk_reason) <= 500),
  confidence numeric(3, 2) not null,
  created_at timestamptz not null default now()
)$s0$,
$s0$create index complaint_ai_classifications_idx on public.complaint_ai_classifications (complaint_id, created_at desc)$s0$,
$s0$alter table public.complaint_ai_classifications enable row level security$s0$,
$s0$revoke all on public.complaint_ai_classifications from public, anon, authenticated$s0$,
$s0$create table public.company_response_ai_checks (
  id uuid primary key default gen_random_uuid(),
  response_id uuid not null references public.company_responses (id) on delete cascade,
  decision_id uuid not null unique,
  adequate boolean not null,
  issue_codes text[] not null default '{}',
  suggested_summary text check (suggested_summary is null or char_length(suggested_summary) <= 1000),
  confidence numeric(3, 2) not null,
  created_at timestamptz not null default now()
)$s0$,
$s0$alter table public.company_response_ai_checks enable row level security$s0$,
$s0$revoke all on public.company_response_ai_checks from public, anon, authenticated$s0$,
$s0$-- Quem escreveu a descrição que o trabalhador lê: a equipe ou a IA (o front mostra "descrição automática").
alter table public.company_responses
  add column summary_source text not null default 'team' check (summary_source in ('team', 'ai'))$s0$,
$s0$-- Risco imediato informado pelo trabalhador (decisão do responsável, 2026-11-29): "Existe risco imediato à sua
-- segurança ou à de alguém?". Nulo = não respondido (casos antigos e front antigo). Só "não" (false) permite
-- triagem automática; "sim" segura o caso para a equipe, sem chamar a IA; sem resposta, o caso também fica com a equipe.
alter table public.complaints add column immediate_risk boolean$s0$,
$s0$-- 6) Gatilhos que alimentam a fila (só com a chave em 'assist' ou 'on').
create function private.ai_enabled()
returns boolean language sql stable security definer set search_path = '' as $$
  select automation <> 'off' from private.ai_settings where id;
$$$s0$,
$s0$revoke all on function private.ai_enabled() from public, anon, authenticated$s0$,
$s0$create function private.ai_enqueue_complaint()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'in_review' and private.ai_enabled() then
    insert into private.ai_jobs (kind, complaint_id) values ('classify_complaint', new.complaint_id)
    on conflict do nothing;
  end if;
  return new;
end;
$$$s0$,
$s0$revoke all on function private.ai_enqueue_complaint() from public, anon, authenticated$s0$,
$s0$create trigger complaint_events_ai_enqueue after insert on public.complaint_events
  for each row execute function private.ai_enqueue_complaint()$s0$,
$s0$create function private.ai_enqueue_response()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.review_status = 'in_review' and private.ai_enabled() then
    insert into private.ai_jobs (kind, complaint_id, response_id) values ('check_response', new.complaint_id, new.id)
    on conflict do nothing;
  end if;
  return new;
end;
$$$s0$,
$s0$revoke all on function private.ai_enqueue_response() from public, anon, authenticated$s0$,
$s0$create trigger company_responses_ai_enqueue after insert on public.company_responses
  for each row execute function private.ai_enqueue_response()$s0$,
$s0$-- 7) Interface da Edge Function (só service_role).
-- Reserva trabalhos e devolve o mínimo para a IA: texto que a empresa lê (ou lerá), período e recorrência; na
-- resposta, também o texto da empresa. Nunca nome, e-mail, CPF, empresa, CNPJ, protocolo ou ids além do job.
create function public.ai_claim(p_limit integer default 5)
returns table (job_id uuid, kind text, shared_text text, incident_period text, recurrence text, response_text text,
               automation text)
language plpgsql security definer set search_path = '' as $$
declare v_state text; v_ids uuid[];
begin
  select s.automation into v_state from private.ai_settings s where s.id;
  -- Reserva perdida (função caiu no meio): o caso fica com a equipe, sem nova tentativa (salvaguarda c).
  with lost as (
    update private.ai_jobs j set status = 'failed', finished_at = now()
    where j.status = 'sending' and j.claimed_at < now() - interval '10 minutes'
    returning j.id, j.kind, j.complaint_id, j.response_id
  )
  insert into public.ai_decisions (job_id, kind, complaint_id, response_id, automation_state, outcome, error_code)
  select l.id, l.kind, l.complaint_id, l.response_id, v_state, 'error', 'stale' from lost l;

  if v_state = 'off' then
    update private.ai_jobs set status = 'skipped', finished_at = now() where status = 'pending';
    return;
  end if;
  -- Caso que a equipe já decidiu antes de a fila andar: não gasta chamada.
  update private.ai_jobs j set status = 'skipped', finished_at = now()
  where j.status = 'pending' and (
    (j.kind = 'classify_complaint' and not exists (select 1 from public.complaints c where c.id = j.complaint_id and c.status = 'in_review'))
    or (j.kind = 'check_response' and not exists (select 1 from public.company_responses r where r.id = j.response_id and r.review_status = 'in_review'))
    or (j.kind = 'classify_complaint' and exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk)));

  -- Sem resposta sobre risco imediato em 15 minutos: não classifica, fica com a equipe (auditado).
  with no_answer as (
    update private.ai_jobs j set status = 'skipped', finished_at = now()
    where j.status = 'pending' and j.kind = 'classify_complaint' and j.created_at < now() - interval '15 minutes'
      and exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk is null)
    returning j.id, j.complaint_id
  )
  insert into public.ai_decisions (job_id, kind, complaint_id, automation_state, outcome, local_flags)
  select n.id, 'classify_complaint', n.complaint_id, v_state, 'kept_flagged', '{no_risk_answer}' from no_answer n;

  -- Só classifica caso com "não" explícito ao risco imediato; sem resposta ainda, espera.
  select array_agg(s.id) into v_ids from (
    select j.id from private.ai_jobs j where j.status = 'pending'
      and (j.kind <> 'classify_complaint'
           or exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk = false))
    order by j.created_at limit greatest(1, least(coalesce(p_limit, 5), 20))
    for update skip locked
  ) s;
  if v_ids is null then return; end if;
  update private.ai_jobs set status = 'sending', claimed_at = now() where id = any (v_ids);

  return query
  select j.id, j.kind, sv.shared_content, c.incident_period, c.recurrence,
         case when j.kind = 'check_response' then r.content end, v_state
  from private.ai_jobs j
  join public.complaints c on c.id = j.complaint_id
  join public.complaint_shared_versions sv on sv.complaint_id = c.id
  left join public.company_responses r on r.id = j.response_id
  where j.id = any (v_ids)
  order by j.created_at;
end;
$$$s0$,
$s0$-- Validação comum do metadado da chamada (p_meta): model_requested, model_returned, prompt_version, prompt_sha256,
-- local_flags[], input_tokens, cached_input_tokens, output_tokens, latency_ms.
create function private.ai_job_take(p_job uuid, p_kind text)
returns private.ai_jobs language plpgsql security definer set search_path = '' as $$
declare v_job private.ai_jobs;
begin
  select * into v_job from private.ai_jobs where id = p_job for update;
  if v_job.id is null or v_job.kind <> p_kind then raise exception 'Trabalho não encontrado.' using errcode = 'P0001'; end if;
  if v_job.status <> 'sending' then raise exception 'Trabalho fora de reserva.' using errcode = 'P0001'; end if;
  update private.ai_jobs set status = 'done', finished_at = now() where id = p_job;
  return v_job;
end;
$$$s0$,
$s0$revoke all on function private.ai_job_take(uuid, text) from public, anon, authenticated$s0$,
$s0$create function private.ai_text_array(p jsonb)
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array(select jsonb_array_elements_text(case when jsonb_typeof(p) = 'array' then p else '[]'::jsonb end)), '{}');
$$$s0$,
$s0$revoke all on function private.ai_text_array(jsonb) from public, anon, authenticated$s0$,
$s0$create function private.ai_int(p jsonb)
returns integer language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p) = 'number' and (p::text)::numeric between 0 and 10000000 then (p::text)::numeric::integer end;
$$$s0$,
$s0$revoke all on function private.ai_int(jsonb) from public, anon, authenticated$s0$,
$s0$-- Manifestação classificada. p_result segue o esquema "classificacao_rp" da função (nomes em português).
create function public.ai_apply_complaint(p_job uuid, p_result jsonb, p_meta jsonb)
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
     or (case when jsonb_typeof(p_result -> 'fatores') = 'array' then jsonb_array_length(p_result -> 'fatores') > 13 else true end)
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
  v_risk := (p_result -> 'risco_alto' ->> 'sim')::boolean or 'RP08' = any (v_codes)
            or exists (select 1 from unnest(v_flags) f where f like 'risk_%');
  v_risk_reason := nullif(left(btrim(coalesce(p_result -> 'risco_alto' ->> 'motivo', '')), 500), '');
  v_risk_cats := array(select x from unnest(private.ai_text_array(p_result -> 'risco_alto' -> 'categorias')) x
                       where x in ('ameaca', 'risco_de_vida', 'violencia', 'assedio_sexual', 'autolesao'));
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
$s0$-- Resposta da empresa conferida. p_result segue o esquema "conferencia_resposta" da função.
create function public.ai_apply_response(p_job uuid, p_result jsonb, p_meta jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_job private.ai_jobs;
  v_state text; v_min numeric; v_review text;
  v_ok boolean; v_issues text[]; v_summary text; v_conf numeric;
  v_flags text[] := private.ai_text_array(p_meta -> 'local_flags');
  v_case_risk boolean;
  v_outcome text; v_decision uuid := gen_random_uuid();
begin
  v_job := private.ai_job_take(p_job, 'check_response');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;

  if jsonb_typeof(p_result) is distinct from 'object'
     or jsonb_typeof(p_result -> 'adequada') is distinct from 'boolean'
     or jsonb_typeof(p_result -> 'problemas') is distinct from 'array'
     or jsonb_typeof(p_result -> 'descricao_para_trabalhador') is distinct from 'string'
     or jsonb_typeof(p_result -> 'confianca') is distinct from 'number' then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, response_id, automation_state, outcome, error_code,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'check_response', v_job.complaint_id, v_job.response_id, v_state, 'error', 'invalid_result',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'error';
  end if;
  v_ok := (p_result ->> 'adequada')::boolean;
  v_issues := array(select x from unnest(private.ai_text_array(p_result -> 'problemas')) x
                    where x in ('retaliacao', 'pressao_ao_trabalhador', 'tentativa_de_identificar', 'dados_pessoais',
                                'linguagem_ofensiva', 'sem_relacao_com_o_relato'));
  -- Código fora da lista conta como problema (a resposta fica em revisão humana).
  if cardinality(v_issues) <> cardinality(private.ai_text_array(p_result -> 'problemas')) then
    v_flags := v_flags || 'invalid_issue'::text;
  end if;
  v_summary := nullif(btrim(p_result ->> 'descricao_para_trabalhador'), '');
  v_conf := least(greatest((p_result ->> 'confianca')::numeric, 0), 1);
  -- Caso com risco alto registrado em qualquer classificação: a resposta nunca sai sozinha.
  v_case_risk := exists (select 1 from public.complaint_ai_classifications k where k.complaint_id = v_job.complaint_id and k.high_risk)
                 or exists (select 1 from public.complaints c where c.id = v_job.complaint_id and c.immediate_risk);

  select review_status into v_review from public.company_responses where id = v_job.response_id for update;
  perform 1 from public.complaints where id = v_job.complaint_id for update;
  v_outcome := case
    when v_review is distinct from 'in_review' then 'superseded'
    when v_state = 'off' then 'kept_switched_off'
    when v_case_risk then 'kept_high_risk'
    when v_state = 'assist' then 'kept_assist'
    when not v_ok or cardinality(v_issues) > 0 or cardinality(v_flags) > 0 then 'kept_flagged'
    when v_summary is null or char_length(v_summary) not between 30 and 1000 or v_conf < v_min then 'kept_low_confidence'
    else 'released' end;

  insert into public.ai_decisions (id, job_id, kind, complaint_id, response_id, automation_state, outcome, model_requested,
    model_returned, prompt_version, prompt_sha256, issue_codes, local_flags, confidence, high_risk,
    input_tokens, cached_input_tokens, output_tokens, latency_ms)
  values (v_decision, p_job, 'check_response', v_job.complaint_id, v_job.response_id, v_state, v_outcome,
    left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40),
    case when p_meta ->> 'prompt_sha256' ~ '^[0-9a-f]{64}$' then p_meta ->> 'prompt_sha256' end,
    v_issues, array(select f from unnest(v_flags) f where f ~ '^[a-z0-9_]{1,40}$'), round(v_conf, 2), v_case_risk,
    private.ai_int(p_meta -> 'input_tokens'), private.ai_int(p_meta -> 'cached_input_tokens'),
    private.ai_int(p_meta -> 'output_tokens'), private.ai_int(p_meta -> 'latency_ms'));

  if v_review is not null then
    insert into public.company_response_ai_checks (response_id, decision_id, adequate, issue_codes, suggested_summary, confidence)
    values (v_job.response_id, v_decision, v_ok, v_issues, left(v_summary, 1000), round(v_conf, 2));
  end if;

  if v_outcome = 'released' then
    -- Mesmo efeito do "liberar" de ops_decide_response, com revisor nulo = IA. Reprovada: nada muda (ADR-0013).
    update public.company_responses set review_status = 'released', worker_summary = v_summary, released_at = now(),
                                        summary_source = 'ai'
    where id = v_job.response_id;
    insert into public.company_response_reviews (response_id, reviewer_id, decision, worker_summary)
    values (v_job.response_id, null, 'released', v_summary);
    update public.complaints set status = 'answered' where id = v_job.complaint_id;
    insert into public.complaint_events (complaint_id, status, actor, note)
    values (v_job.complaint_id, 'answered', 'platform', 'Resposta da empresa conferida automaticamente e liberada ao trabalhador.');
  end if;
  return v_outcome;
end;
$$$s0$,
$s0$-- Falha, timeout ou resposta ilegível da OpenAI: o caso fica com a equipe (salvaguarda c). Sem nova tentativa.
create function public.ai_fail(p_job uuid, p_error_code text, p_meta jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_job private.ai_jobs; v_state text;
begin
  select * into v_job from private.ai_jobs where id = p_job for update;
  if v_job.id is null or v_job.status <> 'sending' then return; end if;
  update private.ai_jobs set status = 'failed', finished_at = now() where id = p_job;
  select automation into v_state from private.ai_settings where id;
  insert into public.ai_decisions (job_id, kind, complaint_id, response_id, automation_state, outcome, error_code,
                                   model_requested, prompt_version, latency_ms)
  values (p_job, v_job.kind, v_job.complaint_id, v_job.response_id, v_state, 'error',
          case when p_error_code ~ '^[a-z0-9_]{1,40}$' then p_error_code else 'unknown' end,
          left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'prompt_version', 40), private.ai_int(p_meta -> 'latency_ms'));
end;
$$$s0$,
$s0$revoke all on function public.ai_claim(integer), public.ai_apply_complaint(uuid, jsonb, jsonb),
  public.ai_apply_response(uuid, jsonb, jsonb), public.ai_fail(uuid, text, jsonb) from public, anon, authenticated$s0$,
$s0$grant execute on function public.ai_claim(integer), public.ai_apply_complaint(uuid, jsonb, jsonb),
  public.ai_apply_response(uuid, jsonb, jsonb), public.ai_fail(uuid, text, jsonb) to service_role$s0$,
$s0$-- 7b) Modo público da chave, para os textos do site acompanharem a automação (decisão do responsável, 2026-11-29).
-- Devolve só 'off', 'assist' ou 'on': sem limite de confiança, sem quem mudou, sem data. Mesmo padrão de pilot_state().
create function public.ai_automation_mode()
returns text language sql stable security definer set search_path = '' as $$
  select automation from private.ai_settings where id;
$$$s0$,
$s0$revoke execute on function public.ai_automation_mode() from public$s0$,
$s0$grant execute on function public.ai_automation_mode() to anon, authenticated$s0$,
$s0$-- 8) Equipe: chave, fila do que a IA reteve e trilha.
create function public.ops_ai_settings()
returns table (automation text, min_confidence numeric, updated_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query select s.automation, s.min_confidence, s.updated_at from private.ai_settings s where s.id;
end;
$$$s0$,
$s0$create function public.ops_set_ai_automation(p_state text, p_reason text, p_min_confidence numeric default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_prev text; v_min numeric; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_state not in ('off', 'assist', 'on') then raise exception 'Estado inválido.' using errcode = 'P0001'; end if;
  if char_length(v_reason) not between 10 and 500 then raise exception 'Informe o motivo (10 a 500 caracteres).' using errcode = 'P0001'; end if;
  if p_min_confidence is not null and p_min_confidence not between 0.50 and 1.00 then
    raise exception 'Confiança mínima entre 0,50 e 1,00.' using errcode = 'P0001';
  end if;
  select automation, min_confidence into v_prev, v_min from private.ai_settings where id for update;
  v_min := coalesce(p_min_confidence, v_min);
  update private.ai_settings set automation = p_state, min_confidence = v_min, updated_at = now(), updated_by = auth.uid() where id;
  insert into public.ai_automation_log (previous_state, new_state, min_confidence, reason, actor_user_id)
  values (v_prev, p_state, v_min, v_reason, auth.uid());
end;
$$$s0$,
$s0$-- Casos em revisão com o resultado mais recente da IA (prioridade, risco, fatores). Sem identidade do trabalhador.
create function public.ops_ai_triage(p_complaint uuid)
returns table (decision_id uuid, created_at timestamptz, outcome text, model_returned text, prompt_version text,
               priority text, high_risk boolean, high_risk_reason text, risk_categories text[], confidence numeric,
               factors jsonb, error_code text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select d.id, d.created_at, d.outcome, d.model_returned, d.prompt_version, d.priority, d.high_risk, k.high_risk_reason,
         d.risk_categories, d.confidence,
         (select coalesce(jsonb_agg(f || jsonb_build_object('name', rp.name) order by rp.position), '[]'::jsonb)
            from jsonb_array_elements(k.factors) f join public.rp_factors rp on rp.code = f ->> 'code'),
         d.error_code
  from public.ai_decisions d
  left join public.complaint_ai_classifications k on k.decision_id = d.id
  where d.complaint_id = p_complaint and d.kind = 'classify_complaint'
  order by d.created_at desc;
end;
$$$s0$,
$s0$-- Fila: o que a IA deixou para a equipe (última decisão de cada caso ainda pendente).
create function public.ops_ai_queue()
returns table (kind text, complaint_id uuid, response_id uuid, protocol text, outcome text, priority text, high_risk boolean,
               immediate_risk boolean, risk_categories text[], issue_codes text[], local_flags text[], confidence numeric,
               error_code text, decided_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select d.kind, d.complaint_id, d.response_id, c.protocol, d.outcome, d.priority, d.high_risk, c.immediate_risk,
         d.risk_categories, d.issue_codes, d.local_flags, d.confidence, d.error_code, d.created_at
  from (select distinct on (x.complaint_id, x.kind, x.response_id) x.* from public.ai_decisions x
        order by x.complaint_id, x.kind, x.response_id, x.created_at desc) d
  join public.complaints c on c.id = d.complaint_id
  where d.outcome <> 'released' and d.outcome <> 'superseded'
    and ((d.kind = 'classify_complaint' and c.status = 'in_review')
      or (d.kind = 'check_response' and exists (select 1 from public.company_responses r
                                                 where r.id = d.response_id and r.review_status = 'in_review')))
  order by c.immediate_risk desc nulls last, d.high_risk desc nulls last, case d.priority when 'alta' then 0 when 'media' then 1 else 2 end, d.created_at;
end;
$$$s0$,
$s0$create function public.ops_ai_response_check(p_response uuid)
returns table (decision_id uuid, created_at timestamptz, outcome text, adequate boolean, issue_codes text[],
               suggested_summary text, confidence numeric, error_code text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query
  select d.id, d.created_at, d.outcome, k.adequate, d.issue_codes, k.suggested_summary, d.confidence, d.error_code
  from public.ai_decisions d left join public.company_response_ai_checks k on k.decision_id = d.id
  where d.response_id = p_response order by d.created_at desc;
end;
$$$s0$,
$s0$create function public.ops_ai_automation_log()
returns table (previous_state text, new_state text, min_confidence numeric, reason text, actor_user_id uuid, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return query select l.previous_state, l.new_state, l.min_confidence, l.reason, l.actor_user_id, l.created_at
               from public.ai_automation_log l order by l.created_at desc;
end;
$$$s0$,
$s0$-- 8b) Trabalhador: resposta à pergunta de risco imediato, logo depois de enviar (create_complaint não muda).
-- Idempotente; "não" pode virar "sim" a qualquer momento; "sim" nunca volta a "não" por aqui (só com a equipe).
-- "Sim": nada vai à IA, o trabalho pendente é descartado e a equipe vê o caso no topo da fila (ops_ai_queue).
create function public.set_complaint_immediate_risk(p_id uuid, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_current boolean; v_owner boolean; v_status public.complaint_status; v_state text;
begin
  if p_risk is null then raise exception 'Responda sim ou não.' using errcode = 'P0001'; end if;
  select c.immediate_risk, c.status, exists (select 1 from public.workers w where w.id = c.worker_id and w.user_id = auth.uid())
    into v_current, v_status, v_owner
  from public.complaints c where c.id = p_id for update;
  if not coalesce(v_owner, false) then raise exception 'Manifestação não encontrada.' using errcode = 'P0001'; end if;
  if v_current is not distinct from p_risk then return; end if;
  if v_current and not p_risk then
    raise exception 'A resposta "sim" sobre risco imediato não pode ser trocada aqui. Fale com a equipe.' using errcode = 'P0001';
  end if;
  update public.complaints set immediate_risk = p_risk where id = p_id;
  if p_risk then
    update private.ai_jobs set status = 'skipped', finished_at = now()
    where complaint_id = p_id and kind = 'classify_complaint' and status = 'pending';
    select automation into v_state from private.ai_settings where id;
    insert into public.ai_decisions (job_id, kind, complaint_id, automation_state, outcome, high_risk, risk_categories, local_flags)
    values (null, 'classify_complaint', p_id, v_state, 'kept_high_risk', true, '{}', '{risk_immediate}');
  end if;
end;
$$$s0$,
$s0$revoke execute on function public.set_complaint_immediate_risk(uuid, boolean) from public, anon$s0$,
$s0$grant execute on function public.set_complaint_immediate_risk(uuid, boolean) to authenticated$s0$,
$s0$-- 9) Empresa: fatores RP da manifestação liberada (indícios a verificar). Sem risco, motivo, confiança nem prioridade.
-- Só a classificação mais recente, só para representante verificado e só depois da liberação.
create function public.get_complaint_rp_factors(p_id uuid)
returns table (code text, name text, reported_situation text, to_verify text, classified_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select f ->> 'code', rp.name, f ->> 'reported_situation', f ->> 'to_verify', k.created_at
  from public.complaints c
  cross join lateral (select * from public.complaint_ai_classifications x where x.complaint_id = c.id
                      order by x.created_at desc limit 1) k
  cross join lateral jsonb_array_elements(k.factors) f
  join public.rp_factors rp on rp.code = f ->> 'code'
  where c.id = p_id and c.status in ('shared', 'answer_in_review', 'answered', 'closed')
    and (public.is_verified_company_user(c.company_id) or public.is_platform_admin())
  order by rp.position;
$$$s0$,
$s0$revoke execute on function public.ops_ai_settings(), public.ops_set_ai_automation(text, text, numeric),
  public.ops_ai_triage(uuid), public.ops_ai_queue(), public.ops_ai_response_check(uuid), public.ops_ai_automation_log(),
  public.get_complaint_rp_factors(uuid) from public, anon$s0$,
$s0$grant execute on function public.ops_ai_settings(), public.ops_set_ai_automation(text, text, numeric),
  public.ops_ai_triage(uuid), public.ops_ai_queue(), public.ops_ai_response_check(uuid), public.ops_ai_automation_log(),
  public.get_complaint_rp_factors(uuid) to authenticated$s0$
]::text[]);

commit;
