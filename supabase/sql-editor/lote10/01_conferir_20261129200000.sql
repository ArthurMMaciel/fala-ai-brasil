-- Conferência do lote 10, passo 01 (20261129200000, alerta interno de risco imediato). Só leitura.
-- Deu certo se TODAS as linhas tiverem ok = true.
with c(n, verificacao, ok) as (values
  (1, 'versão registrada', exists (select 1 from supabase_migrations.schema_migrations where version = '20261129200000')),
  (2, 'fila com coluna complaint_id e tipo team_alert',
      exists (select 1 from information_schema.columns where table_schema = 'private' and table_name = 'notification_outbox' and column_name = 'complaint_id')
      and (select pg_get_constraintdef(oid) like '%team_alert%' from pg_constraint where conname = 'notification_outbox_kind_check' and conrelid = 'private.notification_outbox'::regclass)),
  (3, 'alerta só com motivo immediate_risk e sem trabalhador, empresa ou aviso',
      (select pg_get_constraintdef(oid) like '%immediate_risk%' from pg_constraint where conname = 'notification_outbox_reason_check' and conrelid = 'private.notification_outbox'::regclass)
      and (select pg_get_constraintdef(oid) like '%team_alert%' from pg_constraint where conname = 'notification_outbox_check' and conrelid = 'private.notification_outbox'::regclass)),
  (4, 'gatilho em complaints ativo',
      exists (select 1 from pg_trigger where tgname = 'complaints_immediate_risk_alert' and tgrelid = 'public.complaints'::regclass and tgenabled = 'O')),
  (5, 'função do gatilho fechada a todos',
      not has_function_privilege('authenticated', 'private.enqueue_immediate_risk()', 'execute')
      and not has_function_privilege('anon', 'private.enqueue_immediate_risk()', 'execute')),
  (6, 'reserva nova no lugar da antiga, só para service_role',
      to_regprocedure('public.notification_claim(integer,boolean)') is null
      and to_regprocedure('public.notification_claim(integer,boolean,boolean)') is not null
      and has_function_privilege('service_role', 'public.notification_claim(integer,boolean,boolean)', 'execute')
      and not has_function_privilege('authenticated', 'public.notification_claim(integer,boolean,boolean)', 'execute')
      and not has_function_privilege('anon', 'public.notification_claim(integer,boolean,boolean)', 'execute')),
  (7, 'alerta desligado por padrão na reserva (a v3 publicada não o recebe)',
      (select pg_get_function_arguments(to_regprocedure('public.notification_claim(integer,boolean,boolean)')) like '%p_include_team_alerts boolean DEFAULT false%'))
)
select n, verificacao, coalesce(ok, false) as ok from c
union all select 99, 'RESULTADO GERAL', bool_and(coalesce(ok, false)) from c
order by n;
