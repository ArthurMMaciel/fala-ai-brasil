-- Chave geral da triagem por IA (ADR-0029), pelo SQL Editor de produção. Serve para ligar, pôr em modo assistido e
-- DESLIGAR sem deploy. Reutilizável: troque só as duas linhas marcadas e rode o arquivo inteiro.
--   'off'    : nada roda; o que estiver na fila é descartado na próxima rodada; tudo volta à equipe.
--   'assist' : a IA classifica e sugere; a equipe decide tudo (nada é liberado sozinho).
--   'on'     : liberação automática com as salvaguardas da ADR-0029.
-- A mudança fica em public.ai_automation_log (imutável), com autor nulo = SQL Editor.
begin;
do $chave$
declare
  v_state text := 'off';                                       -- <<< 'off', 'assist' ou 'on'
  v_reason text := 'Escreva aqui o motivo da mudança (10 a 500 caracteres).';  -- <<< motivo
  v_prev text; v_min numeric;
begin
  if v_state not in ('off', 'assist', 'on') then raise exception 'Estado inválido. Nada foi feito.'; end if;
  if char_length(btrim(v_reason)) not between 10 and 500 or v_reason like 'Escreva aqui%' then
    raise exception 'Escreva o motivo (10 a 500 caracteres). Nada foi feito.';
  end if;
  select automation, min_confidence into v_prev, v_min from private.ai_settings where id for update;
  update private.ai_settings set automation = v_state, updated_at = now(), updated_by = null where id;
  insert into public.ai_automation_log (previous_state, new_state, min_confidence, reason, actor_user_id)
  values (v_prev, v_state, v_min, btrim(v_reason), null);
end $chave$;
commit;

select automation, min_confidence, updated_at from private.ai_settings;
