-- Conferência do lote 11, passo 01 (20261129210000, tabela RP interna de 15 códigos). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true. Um erro ao rodar esta consulta também quer dizer que não deu certo.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129210000')),
  (2, '15 códigos internos na ordem da tabela',
      (select count(*) = 15 and string_agg(code, ',' order by position) = 'RP01,RP02,RP03,RP04,RP05,RP06,RP07,RP08,RP09,RP10,RP11,RP12,RP13,RP14,RP15'
       from public.rp_factors)),
  (3, 'RP08 = falta de clareza de papéis', (select name = 'Falta de clareza de papéis e responsabilidades' from public.rp_factors where code = 'RP08')),
  (4, '13 fatores do Guia MTE 2025, p. 7',
      (select count(*) = 13 and bool_and(source_page = 7 and guide_version = 'mte-2025') from public.mte_factors)
      and (select name = 'Eventos violentos ou traumáticos' from public.mte_factors where position = 8)),
  (5, 'ligação ao MTE: 18 linhas, todo código ligado, subcarga (MTE 9) sem código',
      (select count(*) = 18 from public.rp_factor_mte)
      and not exists (select 1 from public.rp_factors r where not exists (select 1 from public.rp_factor_mte l where l.rp_code = r.code))
      and not exists (select 1 from public.rp_factor_mte where mte_position = 9)),
  (6, 'leitura das tabelas só para conta autenticada',
      has_table_privilege('authenticated', 'public.rp_factor_mte', 'select')
      and has_table_privilege('authenticated', 'public.mte_factors', 'select')
      and not has_table_privilege('anon', 'public.rp_factor_mte', 'select')
      and not has_table_privilege('anon', 'public.mte_factors', 'select')),
  (7, 'fatores da empresa: função com mte_factors, sem anon',
      exists (select 1 from pg_proc p where p.proname = 'get_complaint_rp_factors' and 'mte_factors' = any (p.proargnames))
      and has_function_privilege('authenticated', 'public.get_complaint_rp_factors(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.get_complaint_rp_factors(uuid)', 'execute')),
  (8, 'trava de risco sem código RP e com evento_traumatico',
      (select pg_get_functiondef(p.oid) not like '%''RP08'' = any%' and pg_get_functiondef(p.oid) like '%evento_traumatico%'
       from pg_proc p where p.oid = 'public.ai_apply_complaint(uuid,jsonb,jsonb)'::regprocedure)
      and not has_function_privilege('anon', 'public.ai_apply_complaint(uuid,jsonb,jsonb)', 'execute')
      and not has_function_privilege('authenticated', 'public.ai_apply_complaint(uuid,jsonb,jsonb)', 'execute')),
  (9, 'nenhuma classificação gravada', not exists (select 1 from public.complaint_ai_classifications))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
