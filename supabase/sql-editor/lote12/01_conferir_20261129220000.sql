-- Conferência do lote 12, passo 01 (20261129220000, manifestação anônima). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129220000')),
  (2, 'modo do caso obrigatório, sigiloso por padrão, e trabalhador só na sigilosa',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'complaints'
              and column_name = 'mode' and is_nullable = 'NO' and column_default like '%confidential%')
      and exists (select 1 from pg_constraint where conname = 'complaints_mode_worker_check' and conrelid = 'public.complaints'::regclass)
      and not exists (select 1 from public.complaints where mode is null)),
  (3, 'casos que já existiam continuam sigilosos',
      not exists (select 1 from public.complaints where mode = 'confidential' and worker_id is null)),
  (4, 'chave guardada só como hash, sem IP; segredo da prova criado; tabelas fechadas',
      not exists (select 1 from information_schema.columns where table_schema = 'private' and table_name = 'anonymous_access'
                  and column_name not in ('complaint_id', 'key_hash', 'last_access_on'))
      and (select count(*) = 1 from private.anon_secret)
      and not has_table_privilege('authenticated', 'private.anonymous_access', 'select')
      and not has_table_privilege('anon', 'private.anonymous_access', 'select')
      and not has_table_privilege('service_role', 'private.anon_secret', 'select')),
  (5, 'envio só pelo service_role (Edge Function); acompanhamento aberto ao site',
      has_function_privilege('service_role', 'public.anon_create_complaint(jsonb,boolean,text)', 'execute')
      and not has_function_privilege('anon', 'public.anon_create_complaint(jsonb,boolean,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.anon_create_complaint(jsonb,boolean,text)', 'execute')
      and has_function_privilege('anon', 'public.anon_get_complaint(text,text)', 'execute')),
  (6, 'IA: anônima fora da fila, da reserva e da liberação',
      (select prosrc like '%mode = ''anonymous''%' from pg_proc where oid = 'private.ai_enqueue_complaint()'::regprocedure)
      and (select prosrc like '%mode = ''anonymous''%' from pg_proc where oid = 'private.ai_enqueue_response()'::regprocedure)
      and (select prosrc like '%mode = ''anonymous''%' from pg_proc where oid = 'public.ai_claim(integer)'::regprocedure)
      and (select prosrc like '%anonymous_case%' from pg_proc where oid = 'public.ai_apply_complaint(uuid,jsonb,jsonb)'::regprocedure)
      and (select prosrc like '%anonymous_case%' from pg_proc where oid = 'public.ai_apply_response(uuid,jsonb,jsonb)'::regprocedure)),
  (7, 'funções internas fechadas a todos',
      not has_function_privilege('anon', 'private.anon_open(text,text)', 'execute')
      and not has_function_privilege('authenticated', 'private.anon_open(text,text)', 'execute')
      and not has_function_privilege('authenticated', 'private.apply_immediate_risk(uuid,boolean)', 'execute')
      and not has_function_privilege('service_role', 'private.apply_immediate_risk(uuid,boolean)', 'execute')),
  (8, 'nenhuma manifestação anônima ainda (a função de envio não foi publicada)',
      not exists (select 1 from public.complaints where mode = 'anonymous'))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
