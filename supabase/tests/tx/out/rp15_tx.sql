-- GERADO por supabase/tests/tx/build.mjs. Não editar: editar rp15_checks.sql e as migrations.
-- Migrations: 20261129200000_alerta_risco_imediato.sql, 20261129210000_tabela_rp_interna.sql
-- Execução em produção só com liberação escrita do responsável: npx supabase db query --linked < este_arquivo
-- Nada é gravado: subtransação sem COMMIT possível e exceção final. Única sobra: sequências avançadas.
do $tx$
declare
  res jsonb := '{}'::jsonb;
  falhas jsonb := '[]'::jsonb;
  u_w uuid := 'f0000000-0000-0000-0000-000000000041'; u_c uuid := 'f0000000-0000-0000-0000-000000000042'; u_op uuid := 'f0000000-0000-0000-0000-000000000043'; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; cnpj_c text := '16180339000157'; v_co uuid; base jsonb; ok_r jsonb; meta jsonb; cp uuid[] := '{}'; jb uuid[] := '{}'; v_out text; outs text[] := '{}'; i int; v_m text[]; mine uuid[] := '{}';
begin
  begin  -- trava: nada pode commitar daqui para dentro
    -- Sem lock em 3 s, falha limpa em vez de enfileirar o site atrás do DDL. (statement_timeout não se aplica: o
    -- cronômetro começa no DO, que é a instrução de topo; um SET aqui dentro não o rearma.)
    execute 'set local lock_timeout = ''3s''';

    -- 20261129200000_alerta_risco_imediato.sql (13 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129200000') then
      res := res || jsonb_build_object('20261129200000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Alerta interno à equipe quando o trabalhador marca risco imediato (ADR-0029 da sessão ia-automacao; modelo aprovado
-- pelo responsável em 2026-11-29, na sessão do Back). Depende de 20261129180000 (coluna complaints.immediate_risk e
-- set_complaint_immediate_risk, que grava true uma única vez por caso).
--   - fila: kind 'team_alert', reason 'immediate_risk', coluna complaint_id; uma linha por caso (dedupe);
--   - gatilho AFTER UPDATE OF immediate_risk em complaints: false/nulo -> true põe o alerta na fila;
--   - notification_claim ganha p_include_team_alerts (padrão false): a send-notifications publicada (v3) nunca recebe
--     o alerta; a v4 pede true. O alerta vem primeiro na reserva e vai a cada e-mail da equipe (private.platform_admins);
--   - o e-mail leva só o protocolo, que vai só à equipe: sem texto do relato, sem empresa e sem identidade.
--   - Conta no teto de 300 mensagens por dia.
-- Rollback: supabase/tests/rollback/20261129200000_rollback.sql.

set local lock_timeout = '5s'$s0$;
      execute $s0$alter table private.notification_outbox
  add column complaint_id uuid references public.complaints (id) on delete cascade$s0$;
      execute $s0$alter table private.notification_outbox drop constraint notification_outbox_kind_check$s0$;
      execute $s0$alter table private.notification_outbox drop constraint notification_outbox_check$s0$;
      execute $s0$alter table private.notification_outbox drop constraint notification_outbox_reason_check$s0$;
      execute $s0$alter table private.notification_outbox
  add constraint notification_outbox_kind_check check (kind in ('worker_update', 'company_update', 'company_notice', 'team_alert')),
  add constraint notification_outbox_check check (
    (kind = 'worker_update' and worker_id is not null and company_id is null and notice_id is null and complaint_id is null)
    or (kind = 'company_update' and company_id is not null and worker_id is null and notice_id is null and complaint_id is null)
    or (kind = 'company_notice' and notice_id is not null and company_id is not null and worker_id is null and complaint_id is null)
    or (kind = 'team_alert' and complaint_id is not null and worker_id is null and company_id is null and notice_id is null)),
  add constraint notification_outbox_reason_check check (
    (kind = 'worker_update' and reason = 'update')
    or (kind = 'company_update' and reason in ('update', 'released', 'closed', 'response_returned'))
    or (kind = 'company_notice' and reason = 'notice')
    or (kind = 'team_alert' and reason = 'immediate_risk'))$s0$;
      execute $s0$create function private.enqueue_immediate_risk()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.immediate_risk and old.immediate_risk is distinct from true then
    insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason)
    values ('team_alert', new.id, 'team_alert:immediate_risk:' || new.id, 'immediate_risk')
    on conflict (dedupe_key) do nothing;
  end if;
  return new;
end;
$$$s0$;
      execute $s0$revoke all on function private.enqueue_immediate_risk() from public, anon, authenticated, service_role$s0$;
      execute $s0$create trigger complaints_immediate_risk_alert after update of immediate_risk on public.complaints
  for each row execute function private.enqueue_immediate_risk()$s0$;
      execute $s0$-- Reserva: assinatura e retorno mudam (p_include_team_alerts e protocol): drop e create.
drop function public.notification_claim(integer, boolean)$s0$;
      execute $s0$create function public.notification_claim(p_limit integer default 50, p_include_notices boolean default false,
                                          p_include_team_alerts boolean default false)
returns table (outbox_id uuid, kind text, reason text, email text, remaining_today integer, protocol text)
language plpgsql security definer set search_path = '' as $$
declare
  v_day_start timestamptz := (date_trunc('day', now() at time zone 'America/Sao_Paulo')) at time zone 'America/Sao_Paulo';
  v_remaining integer;
  v_ids uuid[];
begin
  -- Manutenção: reserva perdida (queda entre envio e marcação) e retenção.
  update private.notification_outbox set status = 'pending', claimed_at = null
  where status = 'sending' and claimed_at < now() - interval '30 minutes';
  delete from private.notification_outbox
  where status in ('sent', 'suppressed') and coalesce(sent_at, created_at) < now() - interval '90 days';

  v_remaining := 300 - coalesce((select sum(messages_sent) from private.notification_outbox
                                 where status = 'sent' and sent_at >= v_day_start), 0);
  if v_remaining <= 0 then return; end if;

  select array_agg(id) into v_ids from (
    select o.id from private.notification_outbox o
    where o.status = 'pending' and o.next_attempt_at <= now()
      and (o.kind <> 'company_notice' or coalesce(p_include_notices, false))
      and (o.kind <> 'team_alert' or coalesce(p_include_team_alerts, false))
    order by (o.kind = 'team_alert') desc, o.created_at
    limit greatest(1, least(coalesce(p_limit, 50), 200))
    for update skip locked
  ) s;
  if v_ids is null then return; end if;
  update private.notification_outbox set status = 'sending', claimed_at = now() where id = any (v_ids);

  -- Sem destinatário: 'suppressed'. Aviso de empresa que não passa na conferência fica 'approved' em company_notices.
  update private.notification_outbox o set status = 'suppressed', claimed_at = null
  where o.id = any (v_ids) and (
    (o.kind = 'worker_update' and not exists (
       select 1 from public.workers w join auth.users u on u.id = w.user_id
       where w.id = o.worker_id and w.email_updates and u.email is not null))
    or (o.kind = 'company_update' and not exists (
       select 1 from public.company_users cu join auth.users u on u.id = cu.user_id
       where cu.company_id = o.company_id and cu.verification_status = 'verified' and u.email is not null))
    or (o.kind = 'company_notice' and private.company_notice_destination(o.notice_id) is null)
    or (o.kind = 'team_alert' and not exists (
       select 1 from private.platform_admins a join auth.users u on u.id = a.user_id where u.email is not null)));

  return query
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining, null::text
  from private.notification_outbox o
  join public.workers w on w.id = o.worker_id
  join auth.users u on u.id = w.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'worker_update' and w.email_updates and u.email is not null
  union all
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining, null::text
  from private.notification_outbox o
  join public.company_users cu on cu.company_id = o.company_id and cu.verification_status = 'verified'
  join auth.users u on u.id = cu.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'company_update' and u.email is not null
  union all
  select o.id, o.kind, o.reason, lower(private.company_notice_destination(o.notice_id)), v_remaining, null::text
  from private.notification_outbox o
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'company_notice'
  union all
  select o.id, o.kind, o.reason, lower(u.email)::text, v_remaining, c.protocol
  from private.notification_outbox o
  join public.complaints c on c.id = o.complaint_id
  cross join private.platform_admins a
  join auth.users u on u.id = a.user_id
  where o.id = any (v_ids) and o.status = 'sending' and o.kind = 'team_alert' and u.email is not null;
end;
$$$s0$;
      execute $s0$revoke all on function public.notification_claim(integer, boolean, boolean) from public, anon, authenticated$s0$;
      execute $s0$grant execute on function public.notification_claim(integer, boolean, boolean) to service_role$s0$;
      res := res || jsonb_build_object('20261129200000', 'aplicada na transação de teste');
    end if;

    -- 20261129210000_tabela_rp_interna.sql (23 instruções)
    if exists (select 1 from supabase_migrations.schema_migrations where version = '20261129210000') then
      res := res || jsonb_build_object('20261129210000', 'já aplicada em produção; pulada');
    else
      execute $s0$-- Tabela RP interna de 15 códigos, ligada ao Guia MTE 2025 (ADR-0029, revisão de 2026-11-29; modelo aprovado pelo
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

set local lock_timeout = '5s'$s0$;
      execute $s0$do $trava_rp$
begin
  if exists (select 1 from public.complaint_ai_classifications)
     or exists (select 1 from public.ai_decisions where cardinality(factor_codes) > 0) then
    raise exception 'Já existe classificação com os códigos RP antigos. Nada foi feito; avise a sessão da IA.';
  end if;
end $trava_rp$$s0$;
      execute $s0$-- 1) Fatores do Guia MTE 2025 (p. 7), copiados da tabela atual sem reescrita.
create table public.mte_factors (
  position smallint primary key check (position between 1 and 99),
  name text not null,
  possible_consequence text not null,
  source text not null,
  source_page smallint not null,
  guide_version text not null
)$s0$;
      execute $s0$insert into public.mte_factors (position, name, possible_consequence, source, source_page, guide_version)
select position, name, possible_consequence, source, source_page, guide_version from public.rp_factors order by position$s0$;
      execute $s0$alter table public.mte_factors enable row level security$s0$;
      execute $s0$revoke all on public.mte_factors from public, anon, authenticated$s0$;
      execute $s0$grant select on public.mte_factors to authenticated$s0$;
      execute $s0$create policy mte_factors_read on public.mte_factors for select to authenticated using (true)$s0$;
      execute $s0$-- 2) Tabela interna de 15 códigos.
delete from public.rp_factors$s0$;
      execute $s0$alter table public.rp_factors
  drop column possible_consequence,
  drop column source_page,
  drop column guide_version,
  add column table_version text not null default 'rh-2026-11-29'$s0$;
      execute $s0$alter table public.rp_factors alter column table_version drop default$s0$;
      execute $s0$insert into public.rp_factors (code, position, name, source, table_version) values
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
  ('RP15', 15, 'Falhas na comunicação organizacional', 'RH Escuta.Aí, Tabela de riscos psicossociais', 'rh-2026-11-29')$s0$;
      execute $s0$-- 3) Ligação ao Guia MTE 2025. 'equivalente': mesmo fator com outro nome; 'parcial': cobre parte do fator do guia.
-- As ligações marcadas "julgamento" na ADR-0029 são nossas e não estão no guia.
create table public.rp_factor_mte (
  rp_code text not null references public.rp_factors (code) on delete cascade,
  mte_position smallint not null references public.mte_factors (position) on delete cascade,
  link text not null check (link in ('equivalente', 'parcial')),
  primary key (rp_code, mte_position)
)$s0$;
      execute $s0$insert into public.rp_factor_mte (rp_code, mte_position, link) values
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
  ('RP15', 12, 'parcial')$s0$;
      execute $s0$-- Trabalho em condições de difícil comunicação
alter table public.rp_factor_mte enable row level security$s0$;
      execute $s0$revoke all on public.rp_factor_mte from public, anon, authenticated$s0$;
      execute $s0$grant select on public.rp_factor_mte to authenticated$s0$;
      execute $s0$create policy rp_factor_mte_read on public.rp_factor_mte for select to authenticated using (true)$s0$;
      execute $s0$-- 4) Classificação: até 15 fatores; risco alto por sinal, não por código.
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
$$$s0$;
      execute $s0$-- 5) Empresa: fatores com os nomes do MTE ligados (o retorno muda: drop e create, mesmas permissões).
drop function public.get_complaint_rp_factors(uuid)$s0$;
      execute $s0$create function public.get_complaint_rp_factors(p_id uuid)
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
$$$s0$;
      execute $s0$revoke execute on function public.get_complaint_rp_factors(uuid) from public, anon$s0$;
      execute $s0$grant execute on function public.get_complaint_rp_factors(uuid) to authenticated$s0$;
      res := res || jsonb_build_object('20261129210000', 'aplicada na transação de teste');
    end if;

    -- Verificações (rp15_checks.sql)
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
    

    execute 'reset role';
    res := res || jsonb_build_object('falhas', falhas, 'aprovado', jsonb_array_length(falhas) = 0);
    raise exception 'RESULTADOS %', res;
  exception when others then
    if sqlerrm like 'RESULTADOS %' then raise; end if;
    raise exception 'ABORTADO (nada gravado): % [%]', sqlerrm, sqlstate;
  end;
end $tx$;
