-- declare: u_w uuid := 'f0000000-0000-0000-0000-000000000071'; u_op uuid := 'f0000000-0000-0000-0000-000000000072'; u_c uuid := 'f0000000-0000-0000-0000-000000000073'; v_co uuid; addr jsonb := '{"zip_code":"01310100","street_type":"avenue","street_name":"Paulista","number":"1","city":"São Paulo","state":"SP"}'; v_cp uuid; v_prot text; n int; r record; v_admins int;
-- Verificações de 20261129200000 (alerta de risco imediato à equipe). Precisa de 20261129180000 (coluna
-- complaints.immediate_risk). CPF de teste só na transação; contas .invalid. Tudo desfeito no fim.
if exists (select 1 from public.workers where cpf = '27182818205') or exists (select 1 from public.companies where cnpj = '98765007987610') then
  raise exception 'Valor de teste já existe; troque o CPF/CNPJ do teste.'; end if;
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
('00000000-0000-0000-0000-000000000000', u_w, 'authenticated', 'authenticated', 'tx-al-w@teste.invalid', jsonb_build_object('signup_type', 'worker', 'signup', jsonb_build_object('full_name', 'Tx Alerta Trabalhador', 'cpf', '27182818205', 'address', addr)), now(), now()),
('00000000-0000-0000-0000-000000000000', u_op, 'authenticated', 'authenticated', 'tx-al-op@teste.invalid', '{}', now(), now()),
('00000000-0000-0000-0000-000000000000', u_c, 'authenticated', 'authenticated', 'tx-al-c@teste.invalid', jsonb_build_object('signup_type', 'company', 'signup', jsonb_build_object('legal_name', 'Tx Alerta Empresa Ltda', 'cnpj', '98765007987610', 'address', addr)), now(), now());
insert into private.platform_admins (user_id) values (u_op);
select company_id into v_co from public.company_users where user_id = u_c;
select count(*) into v_admins from private.platform_admins a join auth.users u on u.id = a.user_id where u.email is not null;
execute 'set local role authenticated';
perform set_config('request.jwt.claims', json_build_object('sub', u_w, 'role', 'authenticated')::text, true);
v_cp := public.create_complaint(jsonb_build_object('company_id', v_co, 'category', 'Carga de trabalho',
  'title', 'Tx alerta', 'original_content', 'Tx relato.', 'shared_content', 'Tx relato.'), true);
execute 'reset role';
select protocol into v_prot from public.complaints where id = v_cp;
if exists (select 1 from private.notification_outbox where complaint_id = v_cp) then falhas := falhas || jsonb_build_object('alerta sem risco marcado', true); end if;

-- Risco marcado: um alerta na fila; marcar de novo não duplica.
update public.complaints set immediate_risk = true where id = v_cp;
update public.complaints set immediate_risk = true where id = v_cp;
select count(*) into n from private.notification_outbox where complaint_id = v_cp and kind = 'team_alert' and reason = 'immediate_risk' and status = 'pending';
if n <> 1 then falhas := falhas || jsonb_build_object('alertas na fila (esperado 1)', n); end if;
if exists (select 1 from private.notification_outbox where complaint_id = v_cp and (worker_id is not null or company_id is not null or notice_id is not null)) then
  falhas := falhas || jsonb_build_object('alerta com outro alvo', true); end if;
-- Combinação inválida recusada.
begin
  insert into private.notification_outbox (kind, complaint_id, dedupe_key, reason) values ('team_alert', v_cp, 'tx:al:x', 'update');
  falhas := falhas || jsonb_build_object('alerta com motivo errado aceito', true);
exception when check_violation then null; end;

-- Reserva: a assinatura antiga saiu; sem p_include_team_alerts, nada de alerta; com, um por e-mail da equipe e com protocolo.
if to_regprocedure('public.notification_claim(integer,boolean)') is not null then falhas := falhas || jsonb_build_object('reserva antiga continua', true); end if;
execute 'set local role service_role';
select count(*) into n from public.notification_claim(200, true) c where c.kind = 'team_alert';
execute 'reset role';
if n <> 0 then falhas := falhas || jsonb_build_object('reserva sem p_include_team_alerts entregou alerta', n); end if;
update private.notification_outbox set status = 'pending', claimed_at = null where status = 'sending';  -- devolve o que a reserva acima pegou
execute 'set local role service_role';
select count(*) as linhas, count(distinct c.email) as emails, bool_and(c.protocol = v_prot) as protocolo_ok, bool_and(c.reason = 'immediate_risk') as motivo_ok
  into r from public.notification_claim(200, true, true) c where c.kind = 'team_alert';
execute 'reset role';
if r.linhas <> v_admins or r.emails <> v_admins or r.protocolo_ok is distinct from true or r.motivo_ok is distinct from true then
  falhas := falhas || jsonb_build_object('reserva do alerta (uma linha por e-mail da equipe, com protocolo)', jsonb_build_object('linhas', r.linhas, 'equipe', v_admins)); end if;
-- Ninguém de fora reserva.
execute 'set local role authenticated';
begin perform public.notification_claim(10, true, true); falhas := falhas || jsonb_build_object('authenticated reserva a fila', true);
exception when insufficient_privilege then null; end;
execute 'reset role';
res := res || jsonb_build_object('verificações do alerta de risco imediato', 'executadas');
