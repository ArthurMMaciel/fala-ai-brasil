-- Conferência do lote 14, passo 01 (20261214120000, teto da fila de avisos no Resend). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261214120000')),
  (2, 'teto de 60 por dia, contado no dia UTC',
      (select prosrc like '%v_remaining := 60 -%' and prosrc like '%now() at time zone ''UTC''%' and prosrc not like '%300 -%'
       from pg_proc where oid = 'public.notification_claim(integer,boolean,boolean)'::regprocedure)),
  (3, 'reserva continua só para service_role',
      has_function_privilege('service_role', 'public.notification_claim(integer,boolean,boolean)', 'execute')
      and not has_function_privilege('authenticated', 'public.notification_claim(integer,boolean,boolean)', 'execute')
      and not has_function_privilege('anon', 'public.notification_claim(integer,boolean,boolean)', 'execute'))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
