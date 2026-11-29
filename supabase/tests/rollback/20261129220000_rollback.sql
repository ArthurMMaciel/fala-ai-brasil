-- Rollback de 20261129220000 (manifestação anônima, ADR-0030). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- Só roda sem nenhum caso anônimo gravado. Antes: desligar anonymousReportEnabled no site e tirar do ar a Edge Function
-- anon-complaint. Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129220000') then
    raise exception 'A 20261129220000 não está registrada. Nada foi feito.';
  end if;
  if exists (select 1 from public.complaints where mode = 'anonymous') then
    raise exception 'Há manifestação anônima gravada. O rollback apagaria o caso; decida com o responsável. Nada foi feito.';
  end if;
end $trava$;

drop function public.ops_complaint_is_anonymous(uuid);
drop function public.anon_submit_survey(text, text, jsonb);
drop function public.anon_set_immediate_risk(text, text, boolean);
drop function public.anon_rate_response(text, text, uuid, public.complaint_feedback, text);
drop function public.anon_close_complaint(text, text, public.complaint_feedback);
drop function public.anon_share_complaint(text, text, text);
drop function public.anon_get_complaint(text, text);
drop function public.anon_create_complaint(jsonb, boolean, text);

-- Versões anteriores, literais.
create or replace function public.create_complaint(p jsonb, p_share boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_worker uuid;
  v_id uuid;
  v_company uuid;
  v_company_status text;
  v_cnpj text;
  v_manual jsonb := p -> 'company_manual';
  v_shared text := nullif(btrim(p ->> 'shared_content'), '');
  v_list jsonb := p -> 'notice_contacts';
  v_one jsonb := p -> 'notice_contact';
  v_item jsonb;
  v_norm jsonb := '[]'::jsonb;
  v_email text;
  v_phone text;
  v_notice_consent jsonb := p -> 'notice_consent';
begin
  perform private.assert_pilot_open();
  select id into v_worker from public.workers where user_id = auth.uid();
  if v_worker is null then raise exception 'Somente trabalhadores podem registrar manifestações.' using errcode = 'P0001'; end if;
  if p_share and v_shared is null then raise exception 'Escreva a versão que poderá ser compartilhada com a empresa.' using errcode = 'P0001'; end if;

  -- Contatos: só validação de entrada, sem olhar a empresa.
  if v_list is not null and jsonb_typeof(v_list) <> 'null' then
    if v_one is not null and jsonb_typeof(v_one) <> 'null' then
      raise exception 'Envie os contatos em notice_contacts ou em notice_contact, não nos dois.' using errcode = 'P0001';
    end if;
    if jsonb_typeof(v_list) <> 'array' or jsonb_array_length(v_list) not between 1 and 3 then
      raise exception 'Indique de 1 a 3 contatos da empresa.' using errcode = 'P0001';
    end if;
  elsif v_one is not null and jsonb_typeof(v_one) <> 'null' then
    v_list := jsonb_build_array(v_one);
  else
    v_list := null;
  end if;
  if v_list is not null then
    if not p_share then
      raise exception 'O aviso à empresa só é possível quando você envia a versão compartilhável para revisão.' using errcode = 'P0001';
    end if;
    for v_item in select value from jsonb_array_elements(v_list) loop
      if jsonb_typeof(v_item) <> 'object' then raise exception 'Contato para o aviso inválido.' using errcode = 'P0001'; end if;
      v_email := nullif(lower(btrim(coalesce(v_item ->> 'email', ''))), '');
      v_phone := nullif(regexp_replace(coalesce(v_item ->> 'phone', ''), '\D', '', 'g'), '');
      if v_email is null and v_phone is null then
        raise exception 'Informe um e-mail ou um telefone de contato.' using errcode = 'P0001';
      end if;
      if v_email is not null and (char_length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
        raise exception 'Informe um e-mail de contato válido.' using errcode = 'P0001';
      end if;
      if v_phone is not null and v_phone !~ '^\d{10,11}$' then
        raise exception 'Informe um telefone de contato com DDD (10 ou 11 dígitos).' using errcode = 'P0001';
      end if;
      if jsonb_typeof(v_item -> 'possibly_involved') is distinct from 'boolean' then
        raise exception 'Responda se a pessoa desse contato pode estar envolvida no que você relata.' using errcode = 'P0001';
      end if;
      if jsonb_typeof(v_item -> 'consent') is distinct from 'boolean' or not (v_item ->> 'consent')::boolean then
        raise exception 'Para indicar um contato, confirme o uso dele pela equipe.' using errcode = 'P0001';
      end if;
      if v_email is not null and exists (select 1 from jsonb_array_elements(v_norm) x where x ->> 'email' = v_email) then
        raise exception 'O mesmo e-mail foi indicado mais de uma vez.' using errcode = 'P0001';
      end if;
      v_norm := v_norm || jsonb_build_array(jsonb_build_object('email', v_email, 'phone', v_phone,
                                                              'possibly_involved', (v_item ->> 'possibly_involved')::boolean));
    end loop;
  end if;

  -- Consentimento ao aviso: só validação de entrada, sem olhar a empresa.
  if v_notice_consent is not null and jsonb_typeof(v_notice_consent) <> 'null' then
    if jsonb_typeof(v_notice_consent) <> 'boolean' then
      raise exception 'Resposta inválida sobre o aviso à empresa.' using errcode = 'P0001';
    end if;
    if (v_notice_consent)::text = 'true' and not p_share then
      raise exception 'O aviso à empresa só é possível quando você envia a versão compartilhável para revisão.' using errcode = 'P0001';
    end if;
  end if;

  -- Empresa.
  if nullif(p ->> 'company_id', '') is not null then
    select id, registration_status into v_company, v_company_status from public.companies where id = (p ->> 'company_id')::uuid;
    if v_company is null then raise exception 'Empresa não encontrada.' using errcode = 'P0001'; end if;
  else
    v_cnpj := private.norm_cnpj(p ->> 'company_cnpj');
    if not private.valid_cnpj(v_cnpj) then raise exception 'CNPJ inválido.' using errcode = 'P0001'; end if;
    if not exists (select 1 from private.cnpj_cache where cnpj = v_cnpj and not natural_person) then
      if v_manual is null or jsonb_typeof(v_manual) <> 'object'
         or char_length(btrim(coalesce(v_manual ->> 'name', ''))) not between 2 and 160 then
        raise exception 'Informe o nome da empresa (2 a 160 caracteres).' using errcode = 'P0001';
      end if;
      if char_length(btrim(coalesce(v_manual ->> 'city', ''))) not between 2 and 80 then
        raise exception 'Informe o município da empresa.' using errcode = 'P0001';
      end if;
      if upper(btrim(coalesce(v_manual ->> 'state', ''))) not in ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG',
           'PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO') then
        raise exception 'Informe a UF da empresa.' using errcode = 'P0001';
      end if;
    end if;
    if not private.take_quota(auth.uid(), 'prereg_day', 3) then
      raise exception 'Limite de relatos por CNPJ atingido hoje. Tente amanhã.' using errcode = 'P0001';
    end if;
    v_company := private.preregister_company(v_cnpj, v_manual);
    select registration_status into v_company_status from public.companies where id = v_company;
  end if;

  insert into public.complaints (worker_id, company_id, category, title, incident_period, recurrence, expected_outcomes, status)
  values (
    v_worker, v_company, btrim(p ->> 'category'), btrim(p ->> 'title'),
    nullif(btrim(p ->> 'incident_period'), ''), nullif(btrim(p ->> 'recurrence'), ''),
    coalesce(array(select jsonb_array_elements_text(p -> 'expected_outcomes')), '{}'),
    case when p_share then 'in_review'::public.complaint_status else 'received'::public.complaint_status end
  )
  returning id into v_id;
  insert into public.complaint_originals (complaint_id, original_content) values (v_id, btrim(p ->> 'original_content'));
  insert into public.complaint_events (complaint_id, status, actor, note) values (v_id, 'received', 'worker', 'Manifestação registrada.');
  if p_share then
    insert into public.complaint_shared_versions (complaint_id, shared_content) values (v_id, v_shared);
    insert into public.complaint_events (complaint_id, status, actor, note) values (v_id, 'in_review', 'worker', 'Revisão solicitada. A equipe confere a versão antes de liberar à empresa.');
  end if;
  if v_notice_consent is not null and jsonb_typeof(v_notice_consent) = 'boolean' then
    insert into private.complaint_notice_consents (complaint_id, consented) values (v_id, (v_notice_consent)::text = 'true');
  end if;
  -- Um insert por contato, na ordem indicada (created_at distinto preserva a ordem).
  for v_item in select value from jsonb_array_elements(v_norm) loop
    insert into public.complaint_contacts (complaint_id, email, phone, possibly_involved, worker_consented, created_at)
    values (v_id, v_item ->> 'email', v_item ->> 'phone', (v_item ->> 'possibly_involved')::boolean, true, clock_timestamp());
  end loop;
  return v_id;
end;
$$;

create or replace function public.owns_complaint(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.complaints c join public.workers w on w.id = c.worker_id
    where c.id = p_complaint and w.user_id = auth.uid()
  );
$$;

create or replace function public.set_complaint_immediate_risk(p_id uuid, p_risk boolean)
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

create or replace function public.submit_workplace_survey(p_complaint uuid, p jsonb)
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

create or replace function public.my_survey_answered(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.complaint_survey_answered a
                 join public.complaints c on c.id = a.complaint_id join public.workers w on w.id = c.worker_id
                 where a.complaint_id = p_complaint and w.user_id = auth.uid());
$$;

create or replace function private.enqueue_notification()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_worker uuid; v_company uuid; v_updates boolean;
begin
  select c.worker_id, c.company_id, w.email_updates into v_worker, v_company, v_updates
  from public.complaints c join public.workers w on w.id = c.worker_id where c.id = new.complaint_id;
  if v_worker is null then return new; end if;
  if new.actor <> 'worker' then  -- a própria ação do trabalhador não o avisa
    insert into private.notification_outbox (kind, worker_id, dedupe_key, status, reason)
    values ('worker_update', v_worker, 'worker_update:' || new.id, case when v_updates then 'pending' else 'suppressed' end, 'update')
    on conflict (dedupe_key) do nothing;
  end if;
  -- Empresa: liberação (pela equipe) e encerramento (pelo trabalhador). 'closed' só existe depois de liberada.
  if (new.status = 'shared' and new.actor <> 'worker') or new.status = 'closed' then
    insert into private.notification_outbox (kind, company_id, dedupe_key, reason)
    values ('company_update', v_company, 'company_update:' || new.id, case when new.status = 'closed' then 'closed' else 'released' end)
    on conflict (dedupe_key) do nothing;
  end if;
  return new;
end;
$$;

create or replace function private.ai_enqueue_complaint()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'in_review' and private.ai_enabled() then
    insert into private.ai_jobs (kind, complaint_id) values ('classify_complaint', new.complaint_id)
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create or replace function private.ai_enqueue_response()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.review_status = 'in_review' and private.ai_enabled() then
    insert into private.ai_jobs (kind, complaint_id, response_id) values ('check_response', new.complaint_id, new.id)
    on conflict do nothing;
  end if;
  return new;
end;
$$;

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

create or replace function public.ai_apply_response(p_job uuid, p_result jsonb, p_meta jsonb)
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

create or replace function public.ai_claim(p_limit integer default 5)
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

create or replace function private.company_response_stats()
returns table (company_id uuid, released integer, answered integer, rate numeric, avg_hours numeric)
language sql stable security definer set search_path = '' as $$
  with base as (
    select c.company_id,
           coalesce((select min(e.created_at) from public.complaint_events e where e.complaint_id = c.id and e.status = 'shared'), c.created_at) as released_at,
           (select min(r.created_at) from public.company_responses r where r.complaint_id = c.id and r.review_status = 'released') as first_response
    from public.complaints c where c.status in ('shared', 'answer_in_review', 'answered', 'closed')
  )
  select b.company_id, count(*)::int, count(b.first_response)::int,
         100.0 * count(b.first_response) / count(*),
         avg(extract(epoch from (b.first_response - b.released_at)) / 3600) filter (where b.first_response is not null)
  from base b group by b.company_id;
$$;

drop function private.apply_immediate_risk(uuid, boolean);
drop function private.anon_close_ctx();
drop function private.anon_open(text, text);
drop function private.anon_new_key();
drop function private.anon_key_hash(text);
drop function private.anon_ctx();
drop function private.anon_proof(text);
drop table private.anon_secret;
drop table private.anonymous_rate;
drop table private.anonymous_access;
alter table public.response_ratings alter column worker_id set not null;
alter table public.complaints drop constraint complaints_mode_worker_check;
alter table public.complaints alter column worker_id set not null;
alter table public.complaints drop column mode;
delete from supabase_migrations.schema_migrations where version = '20261129220000';
commit;
