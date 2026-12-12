-- Conferência do lote 13, passo 01 (20261212120000, preços e trial do parceiro, TASK-0047). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261212120000')),
  (2, 'Presença no Hub a R$ 109,00', exists (select 1 from public.plans where id = 'partner-presence' and monthly_cents = 10900 and active)),
  (3, 'Destaque no Hub a R$ 149,00', exists (select 1 from public.plans where id = 'partner-highlight' and monthly_cents = 14900 and active)),
  (4, 'cadastro dá 60 dias ao parceiro e continua recusando plano inativo',
      (select prosrc like '%60 days%' and prosrc not like '%90 days%' and prosrc like '%plano indisponível%' from pg_proc
       where oid = to_regprocedure('private.create_subscription(public.plan_audience,jsonb,uuid,uuid,uuid)'))),
  (5, 'função continua security definer com search_path vazio',
      (select prosecdef and proconfig @> array['search_path=""'] from pg_proc
       where oid = to_regprocedure('private.create_subscription(public.plan_audience,jsonb,uuid,uuid,uuid)')))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
