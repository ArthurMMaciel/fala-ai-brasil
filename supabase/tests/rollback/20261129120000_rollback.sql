-- Rollback de 20261129120000 (campos do formulário de contato). SQL Editor de produção, arquivo INTEIRO, uma vez.
-- Volta as funções de 20261105170000 e APAGA as colunas novas (os dados delas se perdem; o pedido em si fica).
-- Antes: o front precisa voltar a chamar a assinatura antiga. Erro = nada foi feito; rode `rollback;` sozinho.
begin;
set local lock_timeout = '5s';
do $trava$
begin
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '20261129120000') then
    raise exception 'A 20261129120000 não está registrada. Nada foi feito.';
  end if;
end $trava$;

drop function public.submit_contact_solicitation(text, text, text, text, text, text, text, text, text, text, text, text, text, text, text);
drop function public.list_contact_solicitations(text, text);

-- Funções de 20261105170000, literais.
create or replace function public.submit_contact_solicitation(
  p_profile text, p_origin text, p_name text, p_email text, p_phone text, p_organization text default null,
  p_website text default null
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_org text := nullif(btrim(coalesce(p_organization, '')), '');
begin
  -- Honeypot: mesma resposta de sucesso para não alimentar automações.
  if nullif(btrim(coalesce(p_website, '')), '') is not null then return; end if;
  if p_profile not in ('worker', 'company', 'partner', 'sponsor')
     or p_origin not in ('worker', 'company', 'partner', 'intelligence', 'sponsor')
     or (p_origin = 'intelligence' and p_profile <> 'company')
     or (p_origin <> 'intelligence' and p_origin <> p_profile)
     or char_length(v_name) not between 2 and 120
     or char_length(v_email) not between 5 and 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or v_phone !~ '^[0-9]{10,11}$'
     or (v_org is not null and char_length(v_org) not between 2 and 120)
  then raise exception 'dados de contato inválidos' using errcode = '22023'; end if;

  -- Uma solicitação por endereço em 15 minutos; não revela se o e-mail já consta.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_email, 0));
  if exists (select 1 from public.contact_solicitations where email = v_email and created_at > now() - interval '15 minutes') then return; end if;
  insert into public.contact_solicitations (profile, landing_origin, full_name, email, phone, organization_name)
  values (p_profile, p_origin, v_name, v_email, v_phone, v_org);
end;
$$;
revoke all on function public.submit_contact_solicitation(text, text, text, text, text, text, text) from public;
grant execute on function public.submit_contact_solicitation(text, text, text, text, text, text, text) to anon, authenticated;

create or replace function public.list_contact_solicitations(p_status text default null, p_profile text default null)
returns table (id uuid, profile text, landing_origin text, full_name text, email text, phone text,
  organization_name text, status text, created_at timestamptz, contacted_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'acesso negado' using errcode = '42501'; end if;
  if p_status is not null and p_status not in ('waiting_contact', 'contacted') then raise exception 'filtro inválido' using errcode = '22023'; end if;
  if p_profile is not null and p_profile not in ('worker', 'company', 'partner', 'sponsor') then raise exception 'filtro inválido' using errcode = '22023'; end if;
  return query
    select c.id, c.profile, c.landing_origin, c.full_name, c.email, c.phone, c.organization_name,
      c.status, c.created_at, c.contacted_at
    from public.contact_solicitations c
    where (p_status is null or c.status = p_status) and (p_profile is null or c.profile = p_profile)
    order by c.created_at desc limit 200;
end;
$$;
revoke all on function public.list_contact_solicitations(text, text) from public, anon;
grant execute on function public.list_contact_solicitations(text, text) to authenticated;

alter table public.contact_solicitations drop constraint contact_solicitations_profile_fields,
  drop column subject, drop column city, drop column state, drop column job_title, drop column employee_range,
  drop column specialty, drop column service_mode, drop column plan_interest;
delete from supabase_migrations.schema_migrations where version = '20261129120000';
commit;
