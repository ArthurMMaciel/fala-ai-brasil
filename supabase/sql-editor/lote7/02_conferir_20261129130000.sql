-- Conferência do lote 7, passo 02 (20261129130000, planos de parceiro). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129130000')),
  (2, 'Presença no Hub a R$ 65,00', exists (select 1 from public.plans where id = 'partner-presence' and monthly_cents = 6500 and active)),
  (3, 'Destaque no Hub a R$ 99,00', exists (select 1 from public.plans where id = 'partner-highlight' and monthly_cents = 9900 and active)),
  (4, 'Profissional e Nacional inativos, sem apagar',
      (select count(*) = 2 from public.plans where id in ('partner-professional', 'partner-national') and not active)),
  (5, 'nenhuma assinatura em plano inativo', not exists (select 1 from public.subscriptions where plan_id in ('partner-professional', 'partner-national'))),
  (6, 'Destaque libera conteúdo e destaque no diretório',
      (select prosrc like '%partner-highlight%' from pg_proc where oid = to_regprocedure('public.partner_has_content_plan(uuid)'))
      and (select prosrc like '%partner-highlight%' from pg_proc where oid = to_regprocedure('public.list_partner_directory()'))),
  (7, 'cadastro recusa plano inativo e dá 90 dias ao parceiro',
      (select prosrc like '%plano indisponível%' and prosrc like '%90 days%' from pg_proc
       where oid = to_regprocedure('private.create_subscription(public.plan_audience,jsonb,uuid,uuid,uuid)')))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
