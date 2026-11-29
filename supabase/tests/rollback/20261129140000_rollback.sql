-- Rollback de 20261129140000 (pesquisa de ambiente de trabalho, ADR-0028). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- APAGA as respostas da pesquisa e o indicador "já respondeu" (não são usados em nenhum outro lugar).
-- Antes: o front precisa deixar de oferecer a pesquisa. Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129140000') then
    raise exception 'A 20261129140000 não está registrada. Nada foi feito.';
  end if;
end $trava$;

drop function public.submit_workplace_survey(uuid, jsonb), public.my_survey_answered(uuid),
  public.company_survey_summary(uuid), public.company_survey_comments(uuid), public.ops_list_survey_comments(),
  public.ops_decide_survey_comment(uuid, text), private.survey_item(jsonb, text, integer);
drop table private.complaint_survey_answered, private.workplace_survey_responses;
delete from supabase_migrations.schema_migrations where version = '20261129140000';
commit;
