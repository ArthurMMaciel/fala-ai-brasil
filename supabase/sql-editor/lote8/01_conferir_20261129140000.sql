-- Conferência do lote 8, passo 01 (20261129140000, pesquisa de ambiente de trabalho). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129140000')),
  (2, 'respostas sem pessoa, manifestação nem data e hora',
      to_regclass('private.workplace_survey_responses') is not null
      and not exists (select 1 from information_schema.columns where table_schema = 'private' and table_name = 'workplace_survey_responses'
                      and column_name in ('user_id', 'worker_id', 'complaint_id', 'created_at', 'updated_at'))),
  (3, 'indicador "já respondeu" à parte, só com a manifestação',
      (select count(*) = 1 from information_schema.columns where table_schema = 'private' and table_name = 'complaint_survey_answered')),
  (4, 'ninguém lê as tabelas direto',
      not has_table_privilege('authenticated', 'private.workplace_survey_responses', 'select')
      and not has_table_privilege('anon', 'private.workplace_survey_responses', 'select')),
  (5, 'funções para trabalhador, empresa e equipe, fechadas ao público',
      to_regprocedure('public.submit_workplace_survey(uuid,jsonb)') is not null
      and to_regprocedure('public.company_survey_summary(uuid)') is not null
      and to_regprocedure('public.ops_decide_survey_comment(uuid,text)') is not null
      and not has_function_privilege('anon', to_regprocedure('public.submit_workplace_survey(uuid,jsonb)'), 'execute')
      and not has_function_privilege('anon', to_regprocedure('public.company_survey_summary(uuid)'), 'execute')),
  (6, 'agregado só de trimestre fechado e com piso de 5',
      (select prosrc like '%< v_current%' and prosrc like '%n >= 5%' from pg_proc where oid = to_regprocedure('public.company_survey_summary(uuid)')))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
