-- Migration 21 : validation d'une inscription et creation de l'adhesion
-- Contenu :
--   1. paiement_inscription_confirme : fonction d'aide (SECURITY DEFINER, droits verifies)
--   2. profils_10_exiger_paiement : BEFORE UPDATE, refuse en_attente -> valide sans paiement
--      d'inscription confirme (roles API seulement, comme les autres gardes)
--   3. profils_10_creer_adhesion : AFTER UPDATE, cree l'adhesion d'inscription et la relie
--      au paiement, dans la meme transaction que la validation
-- Ordre d'execution (alphabetique) :
--   BEFORE : profils_00_garde_update, profils_10_exiger_paiement, trg_profils_matricule, trg_profils_updated_at
--   AFTER  : profils_10_creer_adhesion, profils_zz_journal, trg_profils_synchroniser_role
-- Aucune policy ajoutee (le test rls_profils_mandats compte 8 policies sur profils et mandats_bureau).

-- ---------------------------------------------------------------------------
-- 1. Un paiement d'inscription confirme, non encore rattache a une adhesion, existe-t-il ?
--    Reponse reservee au membre lui-meme et aux admins habilites sur ce profil.
-- ---------------------------------------------------------------------------
create function public.paiement_inscription_confirme(p_profil uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is distinct from p_profil and not public.peut_gerer_profil(p_profil) then
    raise exception 'Accès refusé.' using errcode = '42501';
  end if;

  return exists (
    select 1
    from public.paiements as pa
    where pa.profil_id = p_profil
      and pa.type = 'inscription'
      and pa.statut = 'confirme'
      and not exists (
        select 1 from public.adhesions as a where a.paiement_id = pa.id
      )
  );
end;
$$;

revoke all on function public.paiement_inscription_confirme(uuid) from public, anon;
grant execute on function public.paiement_inscription_confirme(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Garde : pas de validation par l'API sans paiement d'inscription confirme
--    SECURITY INVOKER : current_user reste le role appelant.
--    Le proprietaire (seed, preparation des tests, premier admin) n'est pas bloque.
-- ---------------------------------------------------------------------------
create function public.profils_exiger_paiement()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;

  if not public.paiement_inscription_confirme(new.id) then
    raise exception 'Validation impossible : aucun paiement d''inscription confirmé.'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger profils_10_exiger_paiement
  before update on public.profils
  for each row
  when (old.statut = 'en_attente' and new.statut = 'valide')
  execute function public.profils_exiger_paiement();

-- ---------------------------------------------------------------------------
-- 3. Creation de l'adhesion d'inscription a la validation
--    SECURITY DEFINER : authenticated n'a aucun droit d'ecriture sur adhesions.
--    Sans paiement confirme (validation par le proprietaire), aucune adhesion n'est creee.
--    date_fin est calculee par trg_adhesions_calculer_fin.
-- ---------------------------------------------------------------------------
create function public.profils_creer_adhesion()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_paiement_id uuid;
  v_montant integer;
begin
  select pa.id, pa.montant_fcfa
    into v_paiement_id, v_montant
  from public.paiements as pa
  where pa.profil_id = new.id
    and pa.type = 'inscription'
    and pa.statut = 'confirme'
    and not exists (
      select 1 from public.adhesions as a where a.paiement_id = pa.id
    )
  order by pa.confirme_le, pa.id
  limit 1
  for update of pa;

  if v_paiement_id is null then
    return null;
  end if;

  insert into public.adhesions (profil_id, type, date_debut, montant_fcfa, paiement_id)
  values (
    new.id,
    'inscription',
    (new.valide_le at time zone 'Africa/Porto-Novo')::date,
    v_montant,
    v_paiement_id
  );

  return null;
end;
$$;

create trigger profils_10_creer_adhesion
  after update on public.profils
  for each row
  when (old.statut = 'en_attente' and new.statut = 'valide')
  execute function public.profils_creer_adhesion();

-- ---------------------------------------------------------------------------
-- 4. Privileges sur les fonctions de trigger
-- ---------------------------------------------------------------------------
revoke all on function public.profils_exiger_paiement() from public, anon, authenticated;
revoke all on function public.profils_creer_adhesion() from public, anon, authenticated;