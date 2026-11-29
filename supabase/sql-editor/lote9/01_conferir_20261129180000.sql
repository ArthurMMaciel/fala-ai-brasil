-- Conferência do lote 9, passo 01 (20261129180000, triagem por IA). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true. Um erro ao rodar esta consulta também quer dizer que não deu certo.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129180000')),
  (2, '13 fatores RP na ordem do guia (MTE 2025, p. 7)',
      (select count(*) = 13 and string_agg(code, ',' order by position) = 'RP01,RP02,RP03,RP04,RP05,RP06,RP07,RP08,RP09,RP10,RP11,RP12,RP13'
       from public.rp_factors)),
  (3, 'RP10 = excesso de demandas (sobrecarga)', (select name = 'Excesso de demandas no trabalho (sobrecarga)' from public.rp_factors where code = 'RP10')),
  (4, 'chave da IA desligada', (select automation = 'off' from private.ai_settings)),
  (5, 'fila da IA vazia', not exists (select 1 from private.ai_jobs)),
  (6, 'gatilhos da fila', (select count(*) = 2 from pg_trigger where tgname in ('complaint_events_ai_enqueue', 'company_responses_ai_enqueue'))),
  (7, 'auditoria imutável', (select count(*) = 2 from pg_trigger where tgname in ('ai_decisions_immutable', 'ai_automation_log_immutable'))),
  (8, 'funções da Edge Function só para service_role',
      not has_function_privilege('authenticated', 'public.ai_claim(integer)', 'execute')
      and not has_function_privilege('anon', 'public.ai_apply_complaint(uuid,jsonb,jsonb)', 'execute')
      and has_function_privilege('service_role', 'public.ai_claim(integer)', 'execute')),
  (9, 'conta autenticada não lê a auditoria nem as classificações',
      not has_table_privilege('authenticated', 'public.ai_decisions', 'select')
      and not has_table_privilege('authenticated', 'public.complaint_ai_classifications', 'select')),
  (10, 'descrições existentes marcadas como da equipe', not exists (select 1 from public.company_responses where summary_source <> 'team')),
  (11, 'risco imediato: coluna vazia nos casos existentes e função do trabalhador',
      not exists (select 1 from public.complaints where immediate_risk is not null)
      and has_function_privilege('authenticated', 'public.set_complaint_immediate_risk(uuid,boolean)', 'execute')
      and not has_function_privilege('anon', 'public.set_complaint_immediate_risk(uuid,boolean)', 'execute')),
  (12, 'modo público da chave devolve off', public.ai_automation_mode() = 'off'
      and has_function_privilege('anon', 'public.ai_automation_mode()', 'execute'))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
