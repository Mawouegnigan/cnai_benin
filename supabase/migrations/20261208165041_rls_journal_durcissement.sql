-- Migration 19 : lot RLS 5, lecture du journal reservee a l'admin national
-- et durcissement : le journal devient immuable pour TOUS les roles, y compris
-- service_role et le proprietaire. Les ecritures passent par des fonctions et
-- triggers SECURITY DEFINER.

-- 1. Droits : service_role perd tout, authenticated n'a que la lecture (filtree par RLS)
revoke all on public.journal_admin from service_role;
grant select on public.journal_admin to authenticated;

-- 2. Policy : seul l'admin national valide lit le journal
create policy journal_admin_select on public.journal_admin for select to authenticated
  using ((select public.est_admin_national()));

-- 3. Immuabilite inconditionnelle (plus aucun role exempte)
create or replace function public.journal_admin_immuable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Le journal est en lecture seule.' using errcode = '42501';
end;
$$;

-- 4. Le vidage de table n'est pas vu par le trigger par ligne
create trigger journal_admin_immuable_truncate
  before truncate on public.journal_admin
  for each statement execute function public.journal_admin_immuable();