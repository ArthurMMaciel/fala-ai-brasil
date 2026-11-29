-- MANUTENÇÃO 06: incluir os outros 3 sócios na equipe (private.platform_admins), pedido do responsável em 2026-11-29
-- para o alerta de risco imediato chegar aos 4 sócios.
--
-- ATENÇÃO: entrar na equipe dá acesso a TODA a Operação, não só ao alerta. A pessoa passa a poder:
--   - ler o relato original (com justificativa e trilha);
--   - ver os contatos dos trabalhadores;
--   - liberar ou devolver manifestações e respostas;
--   - verificar representantes;
--   - pausar o piloto, ligar ou desligar a IA e publicar versão dos termos.
-- Inclua só quem vai operar e assinou o termo de confidencialidade.
--
-- Antes: cada sócio cria a conta no painel (Authentication > Users > Add user, com "Auto Confirm User") ou se cadastra
-- no site e confirma o e-mail. Conta de equipe não deve ter perfil de trabalhador ou de empresa: o script recusa.
-- Preencha os 3 e-mails abaixo NO SEU COMPUTADOR, rode o arquivo INTEIRO uma vez e não salve o arquivo preenchido.
-- Tudo ou nada: se um dos e-mails falhar, nenhum entra. Idempotente: quem já é da equipe não duplica.
do $socios$
declare
  v_emails text[] := array['<email-socio-2>', '<email-socio-3>', '<email-socio-4>'];
  v_email text;
  v_uid uuid;
  v_uids uuid[] := '{}';
  i int := 0;
begin
  foreach v_email in array v_emails loop
    i := i + 1;
    if btrim(v_email) like '<email-socio-%' or position('@' in v_email) = 0 then
      raise exception 'Preencha o e-mail % antes de rodar. Nada foi feito.', i;
    end if;
    select id into v_uid from auth.users where lower(email) = lower(btrim(v_email));
    if v_uid is null then
      raise exception 'E-mail %: nenhuma conta com esse e-mail. Crie antes em Authentication > Users > Add user. Nada foi feito.', i;
    end if;
    if not exists (select 1 from auth.users where id = v_uid and email_confirmed_at is not null) then
      raise exception 'E-mail %: a conta existe, mas o e-mail não está confirmado. Nada foi feito.', i;
    end if;
    if exists (select 1 from public.workers where user_id = v_uid) or exists (select 1 from public.company_users where user_id = v_uid) then
      raise exception 'E-mail %: a conta tem perfil de trabalhador ou de empresa. Use outra conta para a equipe. Nada foi feito.', i;
    end if;
    if v_uid = any (v_uids) then
      raise exception 'E-mail % repetido. Nada foi feito.', i;
    end if;
    v_uids := v_uids || v_uid;
  end loop;
  insert into private.platform_admins (user_id) select unnest(v_uids) on conflict do nothing;
end $socios$;

-- Conferência (sem e-mail nem id). Esperado: equipe = 4 e equipe_com_email = 4, que é quem recebe o alerta.
select count(*) as equipe,
       count(*) filter (where u.email is not null and u.email_confirmed_at is not null) as equipe_com_email
from private.platform_admins a join auth.users u on u.id = a.user_id;
