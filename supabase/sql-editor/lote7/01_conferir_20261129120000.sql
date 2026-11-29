-- Conferência do lote 7, passo 01 (20261129120000, campos do formulário de contato). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129120000')),
  (2, 'colunas novas', (select count(*) = 8 from information_schema.columns where table_schema = 'public' and table_name = 'contact_solicitations'
      and column_name in ('subject', 'city', 'state', 'job_title', 'employee_range', 'specialty', 'service_mode', 'plan_interest'))),
  (3, 'envio com os campos novos, aberto ao site',
      to_regprocedure('public.submit_contact_solicitation(text,text,text,text,text,text,text,text,text,text,text,text,text,text,text)') is not null
      and to_regprocedure('public.submit_contact_solicitation(text,text,text,text,text,text,text)') is null
      and has_function_privilege('anon', to_regprocedure('public.submit_contact_solicitation(text,text,text,text,text,text,text,text,text,text,text,text,text,text,text)'), 'execute')),
  (4, 'armadilha antispam mantida', (select prosrc like '%p_website%' from pg_proc
      where oid = to_regprocedure('public.submit_contact_solicitation(text,text,text,text,text,text,text,text,text,text,text,text,text,text,text)'))),
  (5, 'lista da Operação com os campos novos, fechada ao público',
      (select prosrc like '%plan_interest%' from pg_proc where oid = to_regprocedure('public.list_contact_solicitations(text,text)'))
      and not has_function_privilege('anon', to_regprocedure('public.list_contact_solicitations(text,text)'), 'execute'))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
