-- Migration 32 : motif de suspension manuelle (option B)
-- Contenu :
--   1. colonne profils.motif_suspension (texte, 5 a 500 caracteres une fois nettoye)
--   2. droits de colonne pour authenticated (lecture et ecriture) ; la RLS ne change pas
--   3. garde profils_06_garde_suspension (roles API seulement) :
--        - valide -> suspendu : reserve a l'administrateur national, motif obligatoire
--        - suspendu -> valide : le motif est remis a vide (l'historique reste dans le journal)
--        - sinon : le motif ne peut pas changer seul
--   4. journal_profils : meme fonction que la migration 30, avec le motif de suspension
-- La perte automatique de qualite (constater_pertes_membre_actif, proprietaire de la
-- fonction) n'est pas concernee : la garde ne s'applique qu'aux roles anon et authenticated.
-- Aucune policy RLS modifiee, aucune fonction existante autre que journal_profils modifiee.

-- ---------------------------------------------------------------
-- 1. Colonne
-- ---------------------------------------------------------------
alter table public.profils add column motif_suspension text;

alter table public.profils
  add constraint profils_motif_suspension_longueur
  check (
    motif_suspension is null
    or char_length(btrim(motif_suspension)) between 5 and 500
  );

-- ---------------------------------------------------------------
-- 2. Droits de colonne (le revoke general de la migration 3 couvre la nouvelle colonne)
-- ---------------------------------------------------------------
grant select (motif_suspension) on public.profils to authenticated;
grant update (motif_suspension) on public.profils to authenticated;

-- ---------------------------------------------------------------
-- 3. Garde SECURITY INVOKER : current_user reste le role appelant.
-- ---------------------------------------------------------------
create function public.profils_garde_suspension()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;

  if old.statut = 'valide' and new.statut = 'suspendu' then
    if not public.est_admin_national() then
      raise exception 'Seul l''administrateur national peut suspendre un membre.'
        using errcode = '42501';
    end if;

    new.motif_suspension := btrim(coalesce(new.motif_suspension, ''));
    if char_length(new.motif_suspension) < 5 or char_length(new.motif_suspension) > 500 then
      raise exception 'Un motif de suspension est obligatoire (5 a 500 caracteres).'
        using errcode = '23514';
    end if;

  elsif old.statut = 'suspendu' and new.statut = 'valide' then
    new.motif_suspension := null;

  elsif new.motif_suspension is distinct from old.motif_suspension then
    raise exception 'Le motif de suspension ne change qu''avec le statut.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

revoke all on function public.profils_garde_suspension() from public, anon, authenticated;

create trigger profils_06_garde_suspension
  before update on public.profils
  for each row
  when (
    old.statut is distinct from new.statut
    or old.motif_suspension is distinct from new.motif_suspension
  )
  execute function public.profils_garde_suspension();

-- ---------------------------------------------------------------
-- 4. Journal : fonction de la migration 30, plus le motif de suspension.
-- ---------------------------------------------------------------
create or replace function public.journal_profils()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_action public.action_admin;
begin
  if new.statut is distinct from old.statut then
    v_action := (
      case new.statut
        when 'valide' then
          case when old.statut = 'suspendu' then 'reactivation' else 'validation' end
        when 'rejete' then 'rejet'
        when 'suspendu' then
          case when current_setting('app.motif_suspension', true) = 'perte_membre_actif'
               then 'perte_membre_actif' else 'suspension' end
        else 'reouverture'
      end
    )::public.action_admin;

    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      auth.uid(),
      v_action,
      new.id,
      jsonb_build_object(
        'ancien_statut', old.statut::text,
        'nouveau_statut', new.statut::text,
        'matricule', new.matricule,
        'motif_rejet', case when new.statut = 'rejete' then new.motif_rejet else null end,
        'motif_suspension', case when new.statut = 'suspendu' then new.motif_suspension else null end
      )
    );
  end if;

  if new.role is distinct from old.role
     or new.perimetre_departement_id is distinct from old.perimetre_departement_id then
    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      auth.uid(),
      'changement_role',
      new.id,
      jsonb_build_object(
        'ancien_role', old.role::text,
        'nouveau_role', new.role::text,
        'ancien_perimetre', old.perimetre_departement_id,
        'nouveau_perimetre', new.perimetre_departement_id
      )
    );
  end if;

  return null;
end;
$$;
