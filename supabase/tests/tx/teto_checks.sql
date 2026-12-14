-- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000091'; u_op uuid := 'f0000000-0000-0000-0000-000000000092'; u_c uuid := 'f0000000-0000-0000-0000-000000000093'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; v_cp uuid; v_sent int; v_fill int; n int; v_rem int;
-- Verificações de 20261214120000 (teto de 60 por dia UTC na fila de avisos). Usa o alerta de risco imediato
-- (20261129200000) para ter uma linha pendente. CPF e CNPJ de teste só na transação; contas .invalid. Tudo desfeito.
if exists (select 1 from public.workers where cpf = '27182818205') or exists (select 1 from public.companies where cnpj = '98765005987621') then
  raise exception 'Valor de teste já existe; troque o CPF/CNPJ do teste.'; end if;
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-teto-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx Teto Trabalhador', 'cpf', '27182818205', 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-teto-op@teste.invalid', '{}', now(), now()),
('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-teto-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx Teto Empresa Ltda', 'cnpj', '98765005987621', 'address', addr)), now(), now());
insert into private.platform_admins (user_id) values (u_op);
select company_id into v_co from public.company_users where user_id = u_c;
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
v_cp := public.create_complaint(jsonb_build_object('company_id', v_co, 'category', 'Carga de trabalho',
  'title', 'Tx teto', 'original_content', 'Tx relato.', 'shared_content', 'Tx relato.'), true);
perform public.set_complaint_immediate_risk(v_cp, true);  -- põe um alerta pendente na fila
execute 'reset role';

-- O que a produção já enviou hoje (dia UTC) entra na conta; o teste completa até 59 e depois até 60.
select coalesce(sum(messages_sent), 0) into v_sent from private.notification_outbox
where status = 'sent' and sent_at >= (date_trunc('day', now() at time zone 'UTC')) at time zone 'UTC';
v_fill := 59 - v_sent;
if v_fill < 0 then
  res := res || jsonb_build_object('teto', 'produção já passou de 59 hoje; verificação de comportamento pulada');
else
  if v_fill > 0 then
    insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason, status, sent_at, messages_sent)
    values ('team_alert', v_cp, 'tx:teto:enchimento', 'immediate_risk', 'sent', now(), v_fill);
  end if;
  execute 'set local role service_role';
  select count(*), min(c.remaining_today) into n, v_rem from public.notification_claim(200, true, true) c;
  execute 'reset role';
  if n < 1 or v_rem <> 1 then falhas := falhas || jsonb_build_object('com 59 enviados hoje: esperado restante 1', jsonb_build_object('linhas', n, 'restante', v_rem)); end if;
  update private.notification_outbox set status = 'pending', claimed_at = null where status = 'sending';  -- devolve a reserva
  insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason, status, sent_at, messages_sent)
  values ('team_alert', v_cp, 'tx:teto:ultimo', 'immediate_risk', 'sent', now(), 1);
  execute 'set local role service_role';
  select count(*) into n from public.notification_claim(200, true, true);
  execute 'reset role';
  if n <> 0 then falhas := falhas || jsonb_build_object('com 60 enviados hoje: esperado nada reservado', n); end if;
end if;

-- Envio de ontem (dia UTC) não conta no teto de hoje.
update private.notification_outbox set sent_at = (date_trunc('day', now() at time zone 'UTC')) at time zone 'UTC' - interval '1 minute'
where dedupe_key in ('tx:teto:enchimento', 'tx:teto:ultimo');
execute 'set local role service_role';
select count(*), min(c.remaining_today) into n, v_rem from public.notification_claim(200, true, true) c;
execute 'reset role';
if n < 1 or v_rem <> 60 - v_sent then falhas := falhas || jsonb_build_object('envio de ontem (UTC) contou hoje', jsonb_build_object('linhas', n, 'restante', v_rem, 'enviados_hoje', v_sent)); end if;
-- Ninguém de fora reserva.
execute 'set local role authenticated';
begin perform public.notification_claim(10, true, true); falhas := falhas || jsonb_build_object('authenticated reserva a fila', true);
exception when insufficient_privilege then null; end;
execute 'reset role';
res := res || jsonb_build_object('verificações do teto', 'executadas', 'enviados_hoje_em_producao', v_sent);
