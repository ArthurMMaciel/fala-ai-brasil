-- Rollback de 20261129180000 (triagem por IA, ADR-0029). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- ANTES:
--   1) Desligar o agendamento:  select cron.unschedule('ai-triage');
--   2) Exportar a trilha (Table Editor > Export, ou copiar o resultado):
--        select * from public.ai_decisions order by created_at;
--        select * from public.ai_automation_log order by created_at;
--        select id, protocol, status from public.complaints where immediate_risk;   -- casos com risco imediato "sim"
--      O drop abaixo apaga as duas tabelas e a coluna immediate_risk. A trilha imutável só sai junto com a tabela.
--   3) Se quiser, apagar a função no painel (Edge Functions > ai-triage) e o secret OPENAI_API_KEY; revogar a chave
--      no painel da OpenAI.
-- O que NÃO volta: manifestações e respostas já liberadas pela IA continuam liberadas (a empresa já pode ter lido;
-- o trabalhador já pode ter lido a descrição). As descrições escritas pela IA ficam em company_responses.worker_summary.
-- Os casos que a IA reteve continuam em revisão, na fila normal da equipe.
-- Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129180000') then
    raise exception 'A 20261129180000 não está registrada. Nada foi feito.';
  end if;
  if exists (select 1 from private.ai_jobs where status = 'sending') then
    raise exception 'Há trabalho da IA em andamento. Desligue a chave (ops_set_ai_automation off), espere 1 minuto e rode de novo. Nada foi feito.';
  end if;
end $trava$;

drop trigger complaint_events_ai_enqueue on public.complaint_events;
drop trigger company_responses_ai_enqueue on public.company_responses;
drop function private.ai_enqueue_complaint();
drop function private.ai_enqueue_response();

drop function public.set_complaint_immediate_risk(uuid, boolean);
drop function public.ai_automation_mode();
drop function public.get_complaint_rp_factors(uuid);
drop function public.ops_ai_automation_log();
drop function public.ops_ai_response_check(uuid);
drop function public.ops_ai_queue();
drop function public.ops_ai_triage(uuid);
drop function public.ops_set_ai_automation(text, text, numeric);
drop function public.ops_ai_settings();
drop function public.ai_fail(uuid, text, jsonb);
drop function public.ai_apply_response(uuid, jsonb, jsonb);
drop function public.ai_apply_complaint(uuid, jsonb, jsonb);
drop function public.ai_claim(integer);
drop function private.ai_int(jsonb);
drop function private.ai_text_array(jsonb);
drop function private.ai_job_take(uuid, text);
drop function private.ai_enabled();

alter table public.company_responses drop column summary_source;
alter table public.complaints drop column immediate_risk;  -- exportar antes: select id, protocol, status from public.complaints where immediate_risk;
drop table public.company_response_ai_checks;
drop table public.complaint_ai_classifications;
drop table public.ai_decisions;
drop table private.ai_jobs;
drop table public.ai_automation_log;
drop table private.ai_settings;
drop table public.rp_factors;

delete from supabase_migrations.schema_migrations where version = '20261129180000';
commit;
