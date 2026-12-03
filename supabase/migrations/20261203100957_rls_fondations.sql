-- Lot 1 RLS : fonctions d'aide pour les futures policies.
-- SECURITY DEFINER : elles lisent profils sans passer par la RLS de profils,
-- ce qui évite toute récursion quand les policies de profils les appellent.
-- Elles ne renvoient que le résultat pour l'utilisateur connecté (auth.uid()).

create or replace function public.est_admin_national()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profils p
    where p.id = (select auth.uid())
      and p.role = 'admin_national'
      and p.statut = 'valide'
  );
$$;

create or replace function public.perimetre_admin_departement()
returns smallint
language sql
stable
security definer
set search_path = ''
as $$
  select p.perimetre_departement_id
  from public.profils p
  where p.id = (select auth.uid())
    and p.role = 'admin_departement'
    and p.statut = 'valide';
$$;

create or replace function public.est_membre_valide()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profils p
    where p.id = (select auth.uid())
      and p.statut = 'valide'
  );
$$;

-- Privilèges : jamais anon ni public ; authenticated seulement.
revoke all on function public.est_admin_national() from public, anon, authenticated;
revoke all on function public.perimetre_admin_departement() from public, anon, authenticated;
revoke all on function public.est_membre_valide() from public, anon, authenticated;

grant execute on function public.est_admin_national() to authenticated;
grant execute on function public.perimetre_admin_departement() to authenticated;
grant execute on function public.est_membre_valide() to authenticated;