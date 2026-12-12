-- Migration 23 : fonctions de la petition (lecture publique, signature)
-- Principes : petitions et petition_signatures restent fermees a l'API.
-- Trois points d'entree seulement, tous en SECURITY DEFINER avec search_path vide :
--   1. petitions_publiques() : petitions publiees, compteur, et indicateur
--      "signee" pour l'utilisateur connecte. Jamais de noms ni d'identifiants.
--   2. signer_petition(id) : signature de l'utilisateur connecte, idempotente.
--   3. creer_profil_inscription() : signature a l'inscription (case cochee).
-- Les gardes de la migration 8 restent la regle : seule la petition active se
-- signe, une signature est immuable, une seule par profil et par petition.

-- ---------------------------------------------------------------------------
-- 1. Lecture publique des petitions publiees
-- ---------------------------------------------------------------------------
create function public.petitions_publiques()
returns table (
  id            smallint,
  titre         text,
  texte         text,
  active        boolean,
  publiee_le    timestamptz,
  nb_signatures bigint,
  signee        boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    p.id,
    p.titre,
    p.texte,
    p.active,
    p.publiee_le,
    (select count(*) from public.petition_signatures s where s.petition_id = p.id),
    exists (
      select 1
      from public.petition_signatures s
      where s.petition_id = p.id
        and s.profil_id = (select auth.uid())
    )
  from public.petitions p
  where p.publiee_le is not null
  order by p.publiee_le desc, p.id desc
$$;

comment on function public.petitions_publiques() is
  'Petitions publiees (titre, texte, compteur). signee = vrai si l''utilisateur connecte a signe. Aucun nom.';

revoke all on function public.petitions_publiques() from public, anon, authenticated;
grant execute on function public.petitions_publiques() to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Signature par l'utilisateur connecte
-- ---------------------------------------------------------------------------
-- Retourne vrai si la signature vient d'etre enregistree, faux si le membre
-- avait deja signe. L'identite vient de la session, jamais d'un parametre.
-- Profils autorises : en_attente et valide (un profil rejete, suspendu ou
-- archive ne signe pas). La petition doit etre active (garde de la migration 8).
create function public.signer_petition(p_petition_id smallint)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_n   integer;
begin
  if v_uid is null then
    raise exception 'Connexion requise'
      using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.profils p
    where p.id = v_uid
      and p.statut in ('en_attente', 'valide')
  ) then
    raise exception 'Votre profil ne permet pas de signer une petition'
      using errcode = '42501';
  end if;

  insert into public.petition_signatures (petition_id, profil_id)
  values (p_petition_id, v_uid)
  on conflict (profil_id, petition_id) do nothing;

  get diagnostics v_n = row_count;
  return v_n = 1;
end $$;

comment on function public.signer_petition(smallint) is
  'Signe la petition active pour l''utilisateur connecte. Vrai = nouvelle signature, faux = deja signee.';

revoke all on function public.signer_petition(smallint) from public, anon, authenticated;
grant execute on function public.signer_petition(smallint) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Signature a l'inscription
-- ---------------------------------------------------------------------------
-- Meme fonction que la migration 16, avec une seule addition : si les
-- metadonnees portent petition_id, la signature est enregistree dans la meme
-- transaction que le profil. Si la petition n'est pas active (garde de la
-- migration 8), toute la creation du compte est annulee.
create or replace function public.creer_profil_inscription()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  m          jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_petition smallint;
begin
  if m ->> 'inscription' is distinct from 'true' then
    return new;
  end if;

  insert into public.profils
    (id, nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id)
  values (
    new.id,
    btrim(m ->> 'nom'),
    btrim(m ->> 'prenom'),
    new.email,
    btrim(m ->> 'telephone'),
    btrim(m ->> 'profession'),
    btrim(m ->> 'etablissement'),
    (m ->> 'departement_id')::smallint,
    (m ->> 'commune_id')::smallint
  );

  v_petition := nullif(btrim(m ->> 'petition_id'), '')::smallint;
  if v_petition is not null then
    insert into public.petition_signatures (petition_id, profil_id)
    values (v_petition, new.id);
  end if;

  return new;
end $$;

revoke all on function public.creer_profil_inscription() from public, anon, authenticated;
