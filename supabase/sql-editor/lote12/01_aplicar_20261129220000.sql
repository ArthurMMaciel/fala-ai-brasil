-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/pending/20261129220000_manifestacao_anonima.sql. Não editar à mão.
-- Passo 01 de 01. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode `rollback;` sozinho e avise o Back.
-- Depois de rodar: 01_conferir_20261129220000.sql (todas as linhas com ok = true).
-- AVISO: nada muda no site até a Edge Function anon-complaint ser publicada e o front ligar anonymousReportEnabled.
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129220000') then
    raise exception 'A migration 20261129220000 já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129210000') then
    raise exception 'Falta a 20261129210000 (passo anterior). Nada foi feito.';
  end if;
  if not exists (select 1 from private.platform_admins) then
    raise exception 'Ninguém na equipe (private.platform_admins). Rode o passo 00 antes: sem equipe, as respostas ficariam presas em revisão. Nada foi feito.';
  end if;
end $trava$;

-- ======== início da migration 20261129220000_manifestacao_anonima.sql (52 instruções) ========
-- Manifestação anônima, sem conta, acompanhada por protocolo e chave (ADR-0030; desenho aprovado pelo responsável em
-- 2026-11-29, na sessão do Back, com as 6 decisões da ADR).
--   - complaints.mode ('confidential' | 'anonymous'); worker_id nulo só na anônima;
--   - private.anonymous_access: só o SHA-256 da chave (cerca de 100 bits aleatórios), sem IP, e-mail ou hora de acesso;
--   - private.anonymous_rate: contador por hora de HMAC de IP (feito pela Edge Function anon-complaint), apagado em 48 h;
--   - anon_create_complaint só para service_role (a Edge Function); anon_get/anon_* para o site, com protocolo e chave;
--   - no máximo 5 anônimas por empresa por dia; 3 por IP por hora; 30 no total por hora;
--   - IA nunca recebe caso anônimo nem resposta a ele; anônima fora do ranking e da responsividade;
--   - sem e-mail ao trabalhador; o aviso à empresa e o alerta de risco imediato à equipe continuam.
-- Rollback: supabase/tests/rollback/20261129220000_rollback.sql (só sem nenhum caso anônimo gravado).

set local lock_timeout = '5s';

alter table public.complaints add column mode text not null default 'confidential'
  check (mode in ('confidential', 'anonymous'));
alter table public.complaints alter column worker_id drop not null;
alter table public.complaints add constraint complaints_mode_worker_check check (
  (mode = 'confidential' and worker_id is not null) or (mode = 'anonymous' and worker_id is null));
alter table public.response_ratings alter column worker_id drop not null;

create table private.anonymous_access (
  complaint_id uuid primary key references public.complaints (id) on delete cascade,
  key_hash text not null unique check (key_hash ~ '^[0-9a-f]{64}$'),
  last_access_on date
);
revoke all on private.anonymous_access from public, anon, authenticated;

create table private.anonymous_rate (
  bucket text not null check (char_length(bucket) between 3 and 80),
  window_start timestamptz not null,
  hits integer not null default 1,
  primary key (bucket, window_start)
);
revoke all on private.anonymous_rate from public, anon, authenticated;

-- Segredo da prova de acesso (32 bytes aleatórios gerados aqui; ninguém lê fora das funções private).
create table private.anon_secret (
  id boolean primary key default true check (id),
  secret bytea not null default extensions.gen_random_bytes(32)
);
revoke all on private.anon_secret from public, anon, authenticated, service_role;
insert into private.anon_secret default values;

create function private.anon_proof(p_id text)
returns text language sql stable security definer set search_path = '' as $$
  select encode(extensions.hmac(convert_to(p_id || ':' || txid_current()::text, 'UTF8'), s.secret, 'sha256'), 'hex')
  from private.anon_secret s where s.id;
$$;
revoke all on function private.anon_proof(text) from public, anon, authenticated, service_role;

-- Caso aberto nesta transação por protocolo e chave. O id em app.anon_complaint só vale com a prova em app.anon_proof
-- (HMAC do id com o txid atual e o segredo), gravada só por private.anon_open: um set_config de fora não abre nada, e a
-- prova de outra transação não serve. Texto vazio (sobra de transação anterior na mesma conexão) vira nulo.
create function private.anon_ctx()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
  v_id text := nullif(current_setting('app.anon_complaint', true), '');
  v_proof text := nullif(current_setting('app.anon_proof', true), '');
begin
  if v_id is null or v_proof is null or v_proof is distinct from private.anon_proof(v_id) then return null; end if;
  return v_id::uuid;
exception when invalid_text_representation then
  return null;
end;
$$;
revoke all on function private.anon_ctx() from public, anon, authenticated, service_role;

create function private.anon_key_hash(p_key text)
returns text language sql immutable set search_path = '' as $$
  select encode(extensions.digest(upper(regexp_replace(coalesce(p_key, ''), '[^A-Za-z0-9]', '', 'g')), 'sha256'), 'hex');
$$;
revoke all on function private.anon_key_hash(text) from public, anon, authenticated;

-- 20 caracteres de um alfabeto de 31 sem letras ambíguas (sem I, L, O, 0 e 1): cerca de 99 bits.
create function private.anon_new_key()
returns text language plpgsql volatile set search_path = '' as $$
declare
  v_alpha constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea := extensions.gen_random_bytes(20);
  v_key text := '';
begin
  for i in 0..19 loop
    v_key := v_key || substr(v_alpha, (get_byte(v_bytes, i) % 31) + 1, 1);
  end loop;
  return v_key;
end;
$$;
revoke all on function private.anon_new_key() from public, anon, authenticated;

-- Confere protocolo e chave e abre o caso na transação. Mensagem igual para protocolo inexistente, protocolo de
-- manifestação sigilosa e chave errada: não revela se um protocolo é anônimo.
create function private.anon_open(p_protocol text, p_key text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  select c.id into v_id
  from public.complaints c join private.anonymous_access a on a.complaint_id = c.id
  where c.protocol = upper(btrim(coalesce(p_protocol, ''))) and c.mode = 'anonymous'
    and a.key_hash = private.anon_key_hash(p_key);
  if v_id is null then raise exception 'Protocolo ou chave não conferem.' using errcode = 'P0001'; end if;
  update private.anonymous_access set last_access_on = current_date where complaint_id = v_id and last_access_on is distinct from current_date;
  perform set_config('app.anon_complaint', v_id::text, true);
  perform set_config('app.anon_proof', private.anon_proof(v_id::text), true);
  return v_id;
end;
$$;
revoke all on function private.anon_open(text, text) from public, anon, authenticated;

create function private.anon_close_ctx()
returns void language sql volatile set search_path = '' as $$
  select set_config('app.anon_complaint', '', true), set_config('app.anon_proof', '', true);
$$;
revoke all on function private.anon_close_ctx() from public, anon, authenticated;

-- Funções existentes ajustadas (cópia da última versão na main, com as trocas marcadas pelo gerador).

create or replace function public.create_complaint(p jsonb, p_share boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_anon boolean := auth.uid() is null and coalesce(current_setting('app.anon_create', true), '') = 'on';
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
  if not v_anon then
    select id into v_worker from public.workers where user_id = auth.uid();
    if v_worker is null then raise exception 'Somente trabalhadores podem registrar manifestações.' using errcode = 'P0001'; end if;
  end if;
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
    if not v_anon and not private.take_quota(auth.uid(), 'prereg_day', 3) then
      raise exception 'Limite de relatos por CNPJ atingido hoje. Tente amanhã.' using errcode = 'P0001';
    end if;
    v_company := private.preregister_company(v_cnpj, v_manual);
    select registration_status into v_company_status from public.companies where id = v_company;
  end if;

  -- Anônima (ADR-0030): no máximo 5 por empresa por dia (dia de São Paulo); a trava serializa envios simultâneos.
  if v_anon then
    perform pg_advisory_xact_lock(hashtext('anon_complaint:' || v_company::text));
    if (select count(*) from public.complaints
        where company_id = v_company and mode = 'anonymous'
          and created_at >= (date_trunc('day', now() at time zone 'America/Sao_Paulo')) at time zone 'America/Sao_Paulo') >= 5 then
      raise exception 'Não foi possível registrar agora. Tente de novo amanhã.' using errcode = 'P0001';
    end if;
  end if;

  insert into public.complaints (worker_id, mode, company_id, category, title, incident_period, recurrence, expected_outcomes, status)
  values (
    v_worker, case when v_anon then 'anonymous' else 'confidential' end, v_company, btrim(p ->> 'category'), btrim(p ->> 'title'),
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
  ) or coalesce(p_complaint = private.anon_ctx(), false);  -- nunca nulo: "if not owns_complaint" precisa de false
$$;

create function private.apply_immediate_risk(p_id uuid, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_current boolean; v_status public.complaint_status; v_state text;
begin
  if p_risk is null then raise exception 'Responda sim ou não.' using errcode = 'P0001'; end if;
  select c.immediate_risk, c.status into v_current, v_status from public.complaints c where c.id = p_id for update;
  if not found then raise exception 'Manifestação não encontrada.' using errcode = 'P0001'; end if;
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
revoke all on function private.apply_immediate_risk(uuid, boolean) from public, anon, authenticated, service_role;

create or replace function public.set_complaint_immediate_risk(p_id uuid, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_risk is null then raise exception 'Responda sim ou não.' using errcode = 'P0001'; end if;
  if not exists (select 1 from public.complaints c join public.workers w on w.id = c.worker_id
                 where c.id = p_id and w.user_id = auth.uid()) then
    raise exception 'Manifestação não encontrada.' using errcode = 'P0001';
  end if;
  perform private.apply_immediate_risk(p_id, p_risk);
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
  from public.complaints c
  where c.id = p_complaint and public.owns_complaint(c.id)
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
  select public.owns_complaint(p_complaint)
     and exists (select 1 from private.complaint_survey_answered a where a.complaint_id = p_complaint);
$$;

create or replace function private.enqueue_notification()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_worker uuid; v_company uuid; v_updates boolean;
begin
  select c.worker_id, c.company_id, w.email_updates into v_worker, v_company, v_updates
  from public.complaints c left join public.workers w on w.id = c.worker_id where c.id = new.complaint_id;
  if v_company is null then return new; end if;
  if v_worker is not null and new.actor <> 'worker' then  -- anônima: sem e-mail, sem aviso  -- a própria ação do trabalhador não o avisa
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
  if new.status = 'in_review' and private.ai_enabled()
     and not exists (select 1 from public.complaints c where c.id = new.complaint_id and c.mode = 'anonymous') then
    insert into private.ai_jobs (kind, complaint_id) values ('classify_complaint', new.complaint_id)
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create or replace function private.ai_enqueue_response()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.review_status = 'in_review' and private.ai_enabled()
     and not exists (select 1 from public.complaints c where c.id = new.complaint_id and c.mode = 'anonymous') then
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
  v_outcome text; v_decision uuid := gen_random_uuid(); v_anonymous boolean;
begin
  v_job := private.ai_job_take(p_job, 'classify_complaint');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;
  -- ADR-0030: manifestação anônima (e resposta a ela) fica sempre com a equipe, sem texto da IA sobre o relato.
  select coalesce(mode = 'anonymous', false) into v_anonymous from public.complaints where id = v_job.complaint_id for update;
  if v_anonymous then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, automation_state, outcome, local_flags,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'classify_complaint', v_job.complaint_id, v_state, 'kept_flagged', '{anonymous_case}',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'kept_flagged';
  end if;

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
  v_outcome text; v_decision uuid := gen_random_uuid(); v_anonymous boolean;
begin
  v_job := private.ai_job_take(p_job, 'check_response');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;
  -- ADR-0030: manifestação anônima (e resposta a ela) fica sempre com a equipe, sem texto da IA sobre o relato.
  select coalesce(mode = 'anonymous', false) into v_anonymous from public.complaints where id = v_job.complaint_id for update;
  if v_anonymous then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, response_id, automation_state, outcome, local_flags,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'check_response', v_job.complaint_id, v_job.response_id, v_state, 'kept_flagged', '{anonymous_case}',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'kept_flagged';
  end if;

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
    or (j.kind = 'classify_complaint' and exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk))
    or exists (select 1 from public.complaints c where c.id = j.complaint_id and c.mode = 'anonymous'));  -- ADR-0030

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
      and not exists (select 1 from public.complaints c where c.id = j.complaint_id and c.mode = 'anonymous')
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
    from public.complaints c where c.mode = 'confidential' and c.status in ('shared', 'answer_in_review', 'answered', 'closed')
  )
  select b.company_id, count(*)::int, count(b.first_response)::int,
         100.0 * count(b.first_response) / count(*),
         avg(extract(epoch from (b.first_response - b.released_at)) / 3600) filter (where b.first_response is not null)
  from base b group by b.company_id;
$$;

-- Envio: só a Edge Function anon-complaint (service_role), que manda o HMAC do IP. Devolve protocolo e chave uma vez.
create function public.anon_create_complaint(p jsonb, p_share boolean, p_ip_hmac text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_hour timestamptz := date_trunc('hour', now());
  v_hits integer;
  v_id uuid;
  v_key text;
begin
  perform private.assert_pilot_open();
  if coalesce(p_ip_hmac, '') !~ '^[0-9a-f]{16,64}$' then raise exception 'Envio inválido.' using errcode = 'P0001'; end if;
  delete from private.anonymous_rate where window_start < now() - interval '48 hours';
  insert into private.anonymous_rate as r (bucket, window_start) values ('ip:' || p_ip_hmac, v_hour)
  on conflict (bucket, window_start) do update set hits = r.hits + 1 returning hits into v_hits;
  if v_hits > 3 then raise exception 'Muitos envios agora. Tente de novo mais tarde.' using errcode = 'P0001'; end if;
  insert into private.anonymous_rate as r (bucket, window_start) values ('all', v_hour)
  on conflict (bucket, window_start) do update set hits = r.hits + 1 returning hits into v_hits;
  if v_hits > 30 then raise exception 'Muitos envios agora. Tente de novo mais tarde.' using errcode = 'P0001'; end if;

  perform set_config('app.anon_create', 'on', true);
  v_id := public.create_complaint(p, p_share);
  perform set_config('app.anon_create', '', true);

  v_key := private.anon_new_key();
  insert into private.anonymous_access (complaint_id, key_hash) values (v_id, private.anon_key_hash(v_key));
  return jsonb_build_object('protocol', (select protocol from public.complaints where id = v_id), 'key', v_key);
end;
$$;
revoke all on function public.anon_create_complaint(jsonb, boolean, text) from public, anon, authenticated;
grant execute on function public.anon_create_complaint(jsonb, boolean, text) to service_role;

-- Acompanhamento: o mesmo que o trabalhador com conta vê do próprio caso.
create function public.anon_get_complaint(p_protocol text, p_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_id uuid := private.anon_open(p_protocol, p_key); v_out jsonb;
begin
  select jsonb_build_object(
    'complaint', jsonb_build_object('protocol', c.protocol, 'category', c.category, 'title', c.title, 'status', c.status,
                                    'worker_feedback', c.worker_feedback, 'created_at', c.created_at,
                                    'incident_period', c.incident_period, 'recurrence', c.recurrence,
                                    'expected_outcomes', c.expected_outcomes, 'immediate_risk', c.immediate_risk,
                                    'company_name', coalesce(co.trade_name, co.legal_name), 'company_city', ad.city,
                                    'company_state', ad.state),
    'original', (select o.original_content from public.complaint_originals o where o.complaint_id = c.id),
    'shared', (select s.shared_content from public.complaint_shared_versions s where s.complaint_id = c.id),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'status', e.status, 'actor', e.actor, 'note', e.note,
                                                            'created_at', e.created_at) order by e.created_at, e.id)
                        from public.complaint_events e where e.complaint_id = c.id), '[]'::jsonb),
    'responses', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'content', r.content, 'created_at', r.created_at,
                                                               'worker_summary', r.worker_summary, 'released_at', r.released_at,
                                                               'summary_corrected_at', r.summary_corrected_at,
                                                               'summary_source', r.summary_source) order by r.released_at, r.id)
                           from public.company_responses r where r.complaint_id = c.id and r.review_status = 'released'), '[]'::jsonb),
    'ratings', coalesce((select jsonb_agg(jsonb_build_object('response_id', x.response_id, 'rating', x.rating, 'comment', x.comment,
                                                             'created_at', x.created_at))
                         from public.my_response_ratings(c.id) x), '[]'::jsonb),
    'survey_answered', public.my_survey_answered(c.id))
  into v_out
  from public.complaints c join public.companies co on co.id = c.company_id
  left join public.addresses ad on ad.id = co.address_id
  where c.id = v_id;
  perform private.anon_close_ctx();
  return v_out;
end;
$$;

create function public.anon_share_complaint(p_protocol text, p_key text, p_shared text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.share_complaint(private.anon_open(p_protocol, p_key), p_shared);
  perform private.anon_close_ctx();
end;
$$;

create function public.anon_close_complaint(p_protocol text, p_key text, p_feedback public.complaint_feedback)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.close_complaint(private.anon_open(p_protocol, p_key), p_feedback);
  perform private.anon_close_ctx();
end;
$$;

create function public.anon_rate_response(p_protocol text, p_key text, p_response uuid, p_rating public.complaint_feedback,
                                          p_comment text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.anon_open(p_protocol, p_key);
  perform public.rate_response(p_response, p_rating, p_comment);
  perform private.anon_close_ctx();
end;
$$;

create function public.anon_set_immediate_risk(p_protocol text, p_key text, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.apply_immediate_risk(private.anon_open(p_protocol, p_key), p_risk);
  perform private.anon_close_ctx();
end;
$$;

create function public.anon_submit_survey(p_protocol text, p_key text, p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.submit_workplace_survey(private.anon_open(p_protocol, p_key), p);
  perform private.anon_close_ctx();
end;
$$;

revoke all on function public.anon_get_complaint(text, text), public.anon_share_complaint(text, text, text),
  public.anon_close_complaint(text, text, public.complaint_feedback),
  public.anon_rate_response(text, text, uuid, public.complaint_feedback, text),
  public.anon_set_immediate_risk(text, text, boolean), public.anon_submit_survey(text, text, jsonb) from public;
grant execute on function public.anon_get_complaint(text, text), public.anon_share_complaint(text, text, text),
  public.anon_close_complaint(text, text, public.complaint_feedback),
  public.anon_rate_response(text, text, uuid, public.complaint_feedback, text),
  public.anon_set_immediate_risk(text, text, boolean), public.anon_submit_survey(text, text, jsonb) to anon, authenticated;

-- Operação: saber que o caso é anônimo (sem contato possível com quem relatou).
create function public.ops_complaint_is_anonymous(p_id uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return exists (select 1 from public.complaints where id = p_id and mode = 'anonymous');
end;
$$;
revoke all on function public.ops_complaint_is_anonymous(uuid) from public, anon;
grant execute on function public.ops_complaint_is_anonymous(uuid) to authenticated;
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('20261129220000', 'manifestacao_anonima', array[
$s0$-- Manifestação anônima, sem conta, acompanhada por protocolo e chave (ADR-0030; desenho aprovado pelo responsável em
-- 2026-11-29, na sessão do Back, com as 6 decisões da ADR).
--   - complaints.mode ('confidential' | 'anonymous'); worker_id nulo só na anônima;
--   - private.anonymous_access: só o SHA-256 da chave (cerca de 100 bits aleatórios), sem IP, e-mail ou hora de acesso;
--   - private.anonymous_rate: contador por hora de HMAC de IP (feito pela Edge Function anon-complaint), apagado em 48 h;
--   - anon_create_complaint só para service_role (a Edge Function); anon_get/anon_* para o site, com protocolo e chave;
--   - no máximo 5 anônimas por empresa por dia; 3 por IP por hora; 30 no total por hora;
--   - IA nunca recebe caso anônimo nem resposta a ele; anônima fora do ranking e da responsividade;
--   - sem e-mail ao trabalhador; o aviso à empresa e o alerta de risco imediato à equipe continuam.
-- Rollback: supabase/tests/rollback/20261129220000_rollback.sql (só sem nenhum caso anônimo gravado).

set local lock_timeout = '5s'$s0$,
$s0$alter table public.complaints add column mode text not null default 'confidential'
  check (mode in ('confidential', 'anonymous'))$s0$,
$s0$alter table public.complaints alter column worker_id drop not null$s0$,
$s0$alter table public.complaints add constraint complaints_mode_worker_check check (
  (mode = 'confidential' and worker_id is not null) or (mode = 'anonymous' and worker_id is null))$s0$,
$s0$alter table public.response_ratings alter column worker_id drop not null$s0$,
$s0$create table private.anonymous_access (
  complaint_id uuid primary key references public.complaints (id) on delete cascade,
  key_hash text not null unique check (key_hash ~ '^[0-9a-f]{64}$'),
  last_access_on date
)$s0$,
$s0$revoke all on private.anonymous_access from public, anon, authenticated$s0$,
$s0$create table private.anonymous_rate (
  bucket text not null check (char_length(bucket) between 3 and 80),
  window_start timestamptz not null,
  hits integer not null default 1,
  primary key (bucket, window_start)
)$s0$,
$s0$revoke all on private.anonymous_rate from public, anon, authenticated$s0$,
$s0$-- Segredo da prova de acesso (32 bytes aleatórios gerados aqui; ninguém lê fora das funções private).
create table private.anon_secret (
  id boolean primary key default true check (id),
  secret bytea not null default extensions.gen_random_bytes(32)
)$s0$,
$s0$revoke all on private.anon_secret from public, anon, authenticated, service_role$s0$,
$s0$insert into private.anon_secret default values$s0$,
$s0$create function private.anon_proof(p_id text)
returns text language sql stable security definer set search_path = '' as $$
  select encode(extensions.hmac(convert_to(p_id || ':' || txid_current()::text, 'UTF8'), s.secret, 'sha256'), 'hex')
  from private.anon_secret s where s.id;
$$$s0$,
$s0$revoke all on function private.anon_proof(text) from public, anon, authenticated, service_role$s0$,
$s0$-- Caso aberto nesta transação por protocolo e chave. O id em app.anon_complaint só vale com a prova em app.anon_proof
-- (HMAC do id com o txid atual e o segredo), gravada só por private.anon_open: um set_config de fora não abre nada, e a
-- prova de outra transação não serve. Texto vazio (sobra de transação anterior na mesma conexão) vira nulo.
create function private.anon_ctx()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
  v_id text := nullif(current_setting('app.anon_complaint', true), '');
  v_proof text := nullif(current_setting('app.anon_proof', true), '');
begin
  if v_id is null or v_proof is null or v_proof is distinct from private.anon_proof(v_id) then return null; end if;
  return v_id::uuid;
exception when invalid_text_representation then
  return null;
end;
$$$s0$,
$s0$revoke all on function private.anon_ctx() from public, anon, authenticated, service_role$s0$,
$s0$create function private.anon_key_hash(p_key text)
returns text language sql immutable set search_path = '' as $$
  select encode(extensions.digest(upper(regexp_replace(coalesce(p_key, ''), '[^A-Za-z0-9]', '', 'g')), 'sha256'), 'hex');
$$$s0$,
$s0$revoke all on function private.anon_key_hash(text) from public, anon, authenticated$s0$,
$s0$-- 20 caracteres de um alfabeto de 31 sem letras ambíguas (sem I, L, O, 0 e 1): cerca de 99 bits.
create function private.anon_new_key()
returns text language plpgsql volatile set search_path = '' as $$
declare
  v_alpha constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea := extensions.gen_random_bytes(20);
  v_key text := '';
begin
  for i in 0..19 loop
    v_key := v_key || substr(v_alpha, (get_byte(v_bytes, i) % 31) + 1, 1);
  end loop;
  return v_key;
end;
$$$s0$,
$s0$revoke all on function private.anon_new_key() from public, anon, authenticated$s0$,
$s0$-- Confere protocolo e chave e abre o caso na transação. Mensagem igual para protocolo inexistente, protocolo de
-- manifestação sigilosa e chave errada: não revela se um protocolo é anônimo.
create function private.anon_open(p_protocol text, p_key text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  select c.id into v_id
  from public.complaints c join private.anonymous_access a on a.complaint_id = c.id
  where c.protocol = upper(btrim(coalesce(p_protocol, ''))) and c.mode = 'anonymous'
    and a.key_hash = private.anon_key_hash(p_key);
  if v_id is null then raise exception 'Protocolo ou chave não conferem.' using errcode = 'P0001'; end if;
  update private.anonymous_access set last_access_on = current_date where complaint_id = v_id and last_access_on is distinct from current_date;
  perform set_config('app.anon_complaint', v_id::text, true);
  perform set_config('app.anon_proof', private.anon_proof(v_id::text), true);
  return v_id;
end;
$$$s0$,
$s0$revoke all on function private.anon_open(text, text) from public, anon, authenticated$s0$,
$s0$create function private.anon_close_ctx()
returns void language sql volatile set search_path = '' as $$
  select set_config('app.anon_complaint', '', true), set_config('app.anon_proof', '', true);
$$$s0$,
$s0$revoke all on function private.anon_close_ctx() from public, anon, authenticated$s0$,
$s0$-- Funções existentes ajustadas (cópia da última versão na main, com as trocas marcadas pelo gerador).

create or replace function public.create_complaint(p jsonb, p_share boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_anon boolean := auth.uid() is null and coalesce(current_setting('app.anon_create', true), '') = 'on';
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
  if not v_anon then
    select id into v_worker from public.workers where user_id = auth.uid();
    if v_worker is null then raise exception 'Somente trabalhadores podem registrar manifestações.' using errcode = 'P0001'; end if;
  end if;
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
    if not v_anon and not private.take_quota(auth.uid(), 'prereg_day', 3) then
      raise exception 'Limite de relatos por CNPJ atingido hoje. Tente amanhã.' using errcode = 'P0001';
    end if;
    v_company := private.preregister_company(v_cnpj, v_manual);
    select registration_status into v_company_status from public.companies where id = v_company;
  end if;

  -- Anônima (ADR-0030): no máximo 5 por empresa por dia (dia de São Paulo); a trava serializa envios simultâneos.
  if v_anon then
    perform pg_advisory_xact_lock(hashtext('anon_complaint:' || v_company::text));
    if (select count(*) from public.complaints
        where company_id = v_company and mode = 'anonymous'
          and created_at >= (date_trunc('day', now() at time zone 'America/Sao_Paulo')) at time zone 'America/Sao_Paulo') >= 5 then
      raise exception 'Não foi possível registrar agora. Tente de novo amanhã.' using errcode = 'P0001';
    end if;
  end if;

  insert into public.complaints (worker_id, mode, company_id, category, title, incident_period, recurrence, expected_outcomes, status)
  values (
    v_worker, case when v_anon then 'anonymous' else 'confidential' end, v_company, btrim(p ->> 'category'), btrim(p ->> 'title'),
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
$$$s0$,
$s0$create or replace function public.owns_complaint(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.complaints c join public.workers w on w.id = c.worker_id
    where c.id = p_complaint and w.user_id = auth.uid()
  ) or coalesce(p_complaint = private.anon_ctx(), false);  -- nunca nulo: "if not owns_complaint" precisa de false
$$$s0$,
$s0$create function private.apply_immediate_risk(p_id uuid, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_current boolean; v_status public.complaint_status; v_state text;
begin
  if p_risk is null then raise exception 'Responda sim ou não.' using errcode = 'P0001'; end if;
  select c.immediate_risk, c.status into v_current, v_status from public.complaints c where c.id = p_id for update;
  if not found then raise exception 'Manifestação não encontrada.' using errcode = 'P0001'; end if;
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
$s0$revoke all on function private.apply_immediate_risk(uuid, boolean) from public, anon, authenticated, service_role$s0$,
$s0$create or replace function public.set_complaint_immediate_risk(p_id uuid, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_risk is null then raise exception 'Responda sim ou não.' using errcode = 'P0001'; end if;
  if not exists (select 1 from public.complaints c join public.workers w on w.id = c.worker_id
                 where c.id = p_id and w.user_id = auth.uid()) then
    raise exception 'Manifestação não encontrada.' using errcode = 'P0001';
  end if;
  perform private.apply_immediate_risk(p_id, p_risk);
end;
$$$s0$,
$s0$create or replace function public.submit_workplace_survey(p_complaint uuid, p jsonb)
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
  from public.complaints c
  where c.id = p_complaint and public.owns_complaint(c.id)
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
$s0$create or replace function public.my_survey_answered(p_complaint uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.owns_complaint(p_complaint)
     and exists (select 1 from private.complaint_survey_answered a where a.complaint_id = p_complaint);
$$$s0$,
$s0$create or replace function private.enqueue_notification()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_worker uuid; v_company uuid; v_updates boolean;
begin
  select c.worker_id, c.company_id, w.email_updates into v_worker, v_company, v_updates
  from public.complaints c left join public.workers w on w.id = c.worker_id where c.id = new.complaint_id;
  if v_company is null then return new; end if;
  if v_worker is not null and new.actor <> 'worker' then  -- anônima: sem e-mail, sem aviso  -- a própria ação do trabalhador não o avisa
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
$$$s0$,
$s0$create or replace function private.ai_enqueue_complaint()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'in_review' and private.ai_enabled()
     and not exists (select 1 from public.complaints c where c.id = new.complaint_id and c.mode = 'anonymous') then
    insert into private.ai_jobs (kind, complaint_id) values ('classify_complaint', new.complaint_id)
    on conflict do nothing;
  end if;
  return new;
end;
$$$s0$,
$s0$create or replace function private.ai_enqueue_response()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.review_status = 'in_review' and private.ai_enabled()
     and not exists (select 1 from public.complaints c where c.id = new.complaint_id and c.mode = 'anonymous') then
    insert into private.ai_jobs (kind, complaint_id, response_id) values ('check_response', new.complaint_id, new.id)
    on conflict do nothing;
  end if;
  return new;
end;
$$$s0$,
$s0$create or replace function public.ai_apply_complaint(p_job uuid, p_result jsonb, p_meta jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_job private.ai_jobs;
  v_state text; v_min numeric; v_status public.complaint_status;
  v_factors jsonb := '[]'::jsonb; v_codes text[] := '{}'; v_item jsonb;
  v_priority text := p_result ->> 'prioridade';
  v_risk boolean; v_risk_reason text; v_risk_cats text[];
  v_conf numeric; v_scope boolean; v_immediate boolean;
  v_flags text[] := private.ai_text_array(p_meta -> 'local_flags');
  v_outcome text; v_decision uuid := gen_random_uuid(); v_anonymous boolean;
begin
  v_job := private.ai_job_take(p_job, 'classify_complaint');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;
  -- ADR-0030: manifestação anônima (e resposta a ela) fica sempre com a equipe, sem texto da IA sobre o relato.
  select coalesce(mode = 'anonymous', false) into v_anonymous from public.complaints where id = v_job.complaint_id for update;
  if v_anonymous then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, automation_state, outcome, local_flags,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'classify_complaint', v_job.complaint_id, v_state, 'kept_flagged', '{anonymous_case}',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'kept_flagged';
  end if;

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
$s0$create or replace function public.ai_apply_response(p_job uuid, p_result jsonb, p_meta jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_job private.ai_jobs;
  v_state text; v_min numeric; v_review text;
  v_ok boolean; v_issues text[]; v_summary text; v_conf numeric;
  v_flags text[] := private.ai_text_array(p_meta -> 'local_flags');
  v_case_risk boolean;
  v_outcome text; v_decision uuid := gen_random_uuid(); v_anonymous boolean;
begin
  v_job := private.ai_job_take(p_job, 'check_response');
  select automation, min_confidence into v_state, v_min from private.ai_settings where id;
  -- ADR-0030: manifestação anônima (e resposta a ela) fica sempre com a equipe, sem texto da IA sobre o relato.
  select coalesce(mode = 'anonymous', false) into v_anonymous from public.complaints where id = v_job.complaint_id for update;
  if v_anonymous then
    insert into public.ai_decisions (id, job_id, kind, complaint_id, response_id, automation_state, outcome, local_flags,
                                     model_requested, model_returned, prompt_version)
    values (v_decision, p_job, 'check_response', v_job.complaint_id, v_job.response_id, v_state, 'kept_flagged', '{anonymous_case}',
            left(p_meta ->> 'model_requested', 80), left(p_meta ->> 'model_returned', 80), left(p_meta ->> 'prompt_version', 40));
    return 'kept_flagged';
  end if;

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
$s0$create or replace function public.ai_claim(p_limit integer default 5)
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
    or (j.kind = 'classify_complaint' and exists (select 1 from public.complaints c where c.id = j.complaint_id and c.immediate_risk))
    or exists (select 1 from public.complaints c where c.id = j.complaint_id and c.mode = 'anonymous'));  -- ADR-0030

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
      and not exists (select 1 from public.complaints c where c.id = j.complaint_id and c.mode = 'anonymous')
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
$s0$create or replace function private.company_response_stats()
returns table (company_id uuid, released integer, answered integer, rate numeric, avg_hours numeric)
language sql stable security definer set search_path = '' as $$
  with base as (
    select c.company_id,
           coalesce((select min(e.created_at) from public.complaint_events e where e.complaint_id = c.id and e.status = 'shared'), c.created_at) as released_at,
           (select min(r.created_at) from public.company_responses r where r.complaint_id = c.id and r.review_status = 'released') as first_response
    from public.complaints c where c.mode = 'confidential' and c.status in ('shared', 'answer_in_review', 'answered', 'closed')
  )
  select b.company_id, count(*)::int, count(b.first_response)::int,
         100.0 * count(b.first_response) / count(*),
         avg(extract(epoch from (b.first_response - b.released_at)) / 3600) filter (where b.first_response is not null)
  from base b group by b.company_id;
$$$s0$,
$s0$-- Envio: só a Edge Function anon-complaint (service_role), que manda o HMAC do IP. Devolve protocolo e chave uma vez.
create function public.anon_create_complaint(p jsonb, p_share boolean, p_ip_hmac text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_hour timestamptz := date_trunc('hour', now());
  v_hits integer;
  v_id uuid;
  v_key text;
begin
  perform private.assert_pilot_open();
  if coalesce(p_ip_hmac, '') !~ '^[0-9a-f]{16,64}$' then raise exception 'Envio inválido.' using errcode = 'P0001'; end if;
  delete from private.anonymous_rate where window_start < now() - interval '48 hours';
  insert into private.anonymous_rate as r (bucket, window_start) values ('ip:' || p_ip_hmac, v_hour)
  on conflict (bucket, window_start) do update set hits = r.hits + 1 returning hits into v_hits;
  if v_hits > 3 then raise exception 'Muitos envios agora. Tente de novo mais tarde.' using errcode = 'P0001'; end if;
  insert into private.anonymous_rate as r (bucket, window_start) values ('all', v_hour)
  on conflict (bucket, window_start) do update set hits = r.hits + 1 returning hits into v_hits;
  if v_hits > 30 then raise exception 'Muitos envios agora. Tente de novo mais tarde.' using errcode = 'P0001'; end if;

  perform set_config('app.anon_create', 'on', true);
  v_id := public.create_complaint(p, p_share);
  perform set_config('app.anon_create', '', true);

  v_key := private.anon_new_key();
  insert into private.anonymous_access (complaint_id, key_hash) values (v_id, private.anon_key_hash(v_key));
  return jsonb_build_object('protocol', (select protocol from public.complaints where id = v_id), 'key', v_key);
end;
$$$s0$,
$s0$revoke all on function public.anon_create_complaint(jsonb, boolean, text) from public, anon, authenticated$s0$,
$s0$grant execute on function public.anon_create_complaint(jsonb, boolean, text) to service_role$s0$,
$s0$-- Acompanhamento: o mesmo que o trabalhador com conta vê do próprio caso.
create function public.anon_get_complaint(p_protocol text, p_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_id uuid := private.anon_open(p_protocol, p_key); v_out jsonb;
begin
  select jsonb_build_object(
    'complaint', jsonb_build_object('protocol', c.protocol, 'category', c.category, 'title', c.title, 'status', c.status,
                                    'worker_feedback', c.worker_feedback, 'created_at', c.created_at,
                                    'incident_period', c.incident_period, 'recurrence', c.recurrence,
                                    'expected_outcomes', c.expected_outcomes, 'immediate_risk', c.immediate_risk,
                                    'company_name', coalesce(co.trade_name, co.legal_name), 'company_city', ad.city,
                                    'company_state', ad.state),
    'original', (select o.original_content from public.complaint_originals o where o.complaint_id = c.id),
    'shared', (select s.shared_content from public.complaint_shared_versions s where s.complaint_id = c.id),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'status', e.status, 'actor', e.actor, 'note', e.note,
                                                            'created_at', e.created_at) order by e.created_at, e.id)
                        from public.complaint_events e where e.complaint_id = c.id), '[]'::jsonb),
    'responses', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'content', r.content, 'created_at', r.created_at,
                                                               'worker_summary', r.worker_summary, 'released_at', r.released_at,
                                                               'summary_corrected_at', r.summary_corrected_at,
                                                               'summary_source', r.summary_source) order by r.released_at, r.id)
                           from public.company_responses r where r.complaint_id = c.id and r.review_status = 'released'), '[]'::jsonb),
    'ratings', coalesce((select jsonb_agg(jsonb_build_object('response_id', x.response_id, 'rating', x.rating, 'comment', x.comment,
                                                             'created_at', x.created_at))
                         from public.my_response_ratings(c.id) x), '[]'::jsonb),
    'survey_answered', public.my_survey_answered(c.id))
  into v_out
  from public.complaints c join public.companies co on co.id = c.company_id
  left join public.addresses ad on ad.id = co.address_id
  where c.id = v_id;
  perform private.anon_close_ctx();
  return v_out;
end;
$$$s0$,
$s0$create function public.anon_share_complaint(p_protocol text, p_key text, p_shared text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.share_complaint(private.anon_open(p_protocol, p_key), p_shared);
  perform private.anon_close_ctx();
end;
$$$s0$,
$s0$create function public.anon_close_complaint(p_protocol text, p_key text, p_feedback public.complaint_feedback)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.close_complaint(private.anon_open(p_protocol, p_key), p_feedback);
  perform private.anon_close_ctx();
end;
$$$s0$,
$s0$create function public.anon_rate_response(p_protocol text, p_key text, p_response uuid, p_rating public.complaint_feedback,
                                          p_comment text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.anon_open(p_protocol, p_key);
  perform public.rate_response(p_response, p_rating, p_comment);
  perform private.anon_close_ctx();
end;
$$$s0$,
$s0$create function public.anon_set_immediate_risk(p_protocol text, p_key text, p_risk boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.apply_immediate_risk(private.anon_open(p_protocol, p_key), p_risk);
  perform private.anon_close_ctx();
end;
$$$s0$,
$s0$create function public.anon_submit_survey(p_protocol text, p_key text, p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.submit_workplace_survey(private.anon_open(p_protocol, p_key), p);
  perform private.anon_close_ctx();
end;
$$$s0$,
$s0$revoke all on function public.anon_get_complaint(text, text), public.anon_share_complaint(text, text, text),
  public.anon_close_complaint(text, text, public.complaint_feedback),
  public.anon_rate_response(text, text, uuid, public.complaint_feedback, text),
  public.anon_set_immediate_risk(text, text, boolean), public.anon_submit_survey(text, text, jsonb) from public$s0$,
$s0$grant execute on function public.anon_get_complaint(text, text), public.anon_share_complaint(text, text, text),
  public.anon_close_complaint(text, text, public.complaint_feedback),
  public.anon_rate_response(text, text, uuid, public.complaint_feedback, text),
  public.anon_set_immediate_risk(text, text, boolean), public.anon_submit_survey(text, text, jsonb) to anon, authenticated$s0$,
$s0$-- Operação: saber que o caso é anônimo (sem contato possível com quem relatou).
create function public.ops_complaint_is_anonymous(p_id uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  return exists (select 1 from public.complaints where id = p_id and mode = 'anonymous');
end;
$$$s0$,
$s0$revoke all on function public.ops_complaint_is_anonymous(uuid) from public, anon$s0$,
$s0$grant execute on function public.ops_complaint_is_anonymous(uuid) to authenticated$s0$
]::text[]);

commit;
