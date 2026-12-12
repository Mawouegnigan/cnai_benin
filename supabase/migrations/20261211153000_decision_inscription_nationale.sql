-- Migration 22 : seul l'administrateur national decide d'une inscription
-- Contenu :
--   profils_05_reserver_decision_nationale : BEFORE UPDATE, refuse en_attente -> valide
--   et en_attente -> rejete a tout role API qui n'est pas administrateur national
--   (roles API seulement, comme les autres gardes : le proprietaire n'est pas bloque).
-- Ordre d'execution (alphabetique) :
--   BEFORE : profils_00_garde_update, profils_05_reserver_decision_nationale,
--            profils_10_exiger_paiement, trg_profils_matricule, trg_profils_updated_at
--   AFTER  : inchange
-- Le 05 passe avant le 10 : un admin de departement recoit l'erreur de droits (42501)
-- et non l'erreur de paiement (23514).
-- Aucune policy ajoutee, aucune fonction existante modifiee. La reouverture
-- (rejete -> en_attente) et la suspension ne sont pas concernees par cette garde.

-- ---------------------------------------------------------------------------
-- 1. Garde : validation et rejet d'une inscription reserves a l'admin national
--    SECURITY INVOKER : current_user reste le role appelant.
--    est_admin_national() exige un profil valide avec un mandat national.
-- ---------------------------------------------------------------------------
create function public.profils_reserver_decision_nationale()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;

  if not public.est_admin_national() then
    raise exception 'Seul l''administrateur national peut valider ou rejeter une inscription.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger profils_05_reserver_decision_nationale
  before update on public.profils
  for each row
  when (old.statut = 'en_attente' and new.statut in ('valide', 'rejete'))
  execute function public.profils_reserver_decision_nationale();

-- ---------------------------------------------------------------------------
-- 2. Privileges sur la fonction de trigger
-- ---------------------------------------------------------------------------
revoke all on function public.profils_reserver_decision_nationale() from public, anon, authenticated;
