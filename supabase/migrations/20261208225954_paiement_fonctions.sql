-- Migration 20 : fonctions de paiement (creation et confirmation idempotentes)
-- Contenu : parametre du delai d'expiration, index unique partiel (un seul paiement
--           en attente par membre), creer_paiement_inscription, confirmer_paiement,
--           droits reserves a service_role, retrait de ses droits directs sur
--           paiements et compteurs_quittance.
-- Les deux fonctions sont SECURITY DEFINER, search_path vide, executables par
-- service_role seul. Pas de policy RLS ici.

-- ---------------------------------------------------------------
-- Parametre : delai d'expiration d'un paiement en attente (minutes)
-- ---------------------------------------------------------------
insert into public.parametres (cle, valeur, description, publique)
values (
  'delai_paiement_attente_minutes',
  '30'::jsonb,
  'Duree en minutes apres laquelle un paiement en attente est considere expire',
  false
);

-- ---------------------------------------------------------------
-- Un seul paiement en attente par membre, quel que soit son type.
-- Les dons n'ont pas de profil : ils restent hors de l'index.
-- ---------------------------------------------------------------
create unique index paiements_un_en_attente_par_profil
  on public.paiements (profil_id)
  where statut = 'en_attente' and profil_id is not null;

-- ---------------------------------------------------------------
-- creer_paiement_inscription : idempotente.
-- Paiement en attente recent : renvoie sa reference.
-- Paiement en attente expire : il passe a echoue (journal paiement_expire),
-- puis un nouveau paiement est cree.
-- Un paiement en attente d'un autre type que l'inscription est refuse.
-- ---------------------------------------------------------------
create function public.creer_paiement_inscription(p_profil uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_montant integer;
  v_delai integer;
  v_simulation boolean;
  v_exist public.paiements%rowtype;
  v_reference text;
begin
  if p_profil is null
     or not exists (select 1 from public.profils where id = p_profil) then
    raise exception 'Membre introuvable' using errcode = 'P0002';
  end if;

  -- serialise les appels simultanes pour un meme membre
  perform pg_advisory_xact_lock(
    hashtextextended('paiement_inscription:' || p_profil::text, 0));

  if exists (
    select 1 from public.paiements
    where profil_id = p_profil and type = 'inscription' and statut = 'confirme'
  ) then
    raise exception 'L''inscription est deja payee' using errcode = '23514';
  end if;

  select (valeur #>> '{}')::integer into v_montant
  from public.parametres where cle = 'montant_inscription_fcfa';
  select (valeur #>> '{}')::integer into v_delai
  from public.parametres where cle = 'delai_paiement_attente_minutes';
  select (valeur #>> '{}')::boolean into v_simulation
  from public.parametres where cle = 'paiement_mode_simulation';

  if v_montant is null or v_montant <= 0
     or v_delai is null or v_delai < 0
     or v_simulation is null then
    raise exception 'Parametres de paiement invalides' using errcode = '55000';
  end if;

  select * into v_exist
  from public.paiements
  where profil_id = p_profil and statut = 'en_attente'
  for update;

  if found then
    if v_exist.type <> 'inscription' then
      raise exception 'Un autre paiement est deja en attente pour ce membre'
        using errcode = '23514';
    end if;

    if v_exist.reference_fedapay is not null
       and v_exist.created_at > now() - make_interval(mins => v_delai) then
      return v_exist.reference_fedapay;
    end if;

    update public.paiements set statut = 'echoue' where id = v_exist.id;

    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      null, 'paiement_expire', p_profil,
      jsonb_build_object(
        'paiement_id', v_exist.id,
        'reference', v_exist.reference_fedapay,
        'montant_fcfa', v_exist.montant_fcfa
      )
    );
  end if;

  v_reference := case when v_simulation then 'SIM-' else 'CNAI-' end
    || upper(replace(gen_random_uuid()::text, '-', ''));

  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation)
  values ('inscription', v_montant, p_profil, v_reference, v_simulation);

  return v_reference;
end;
$$;

-- ---------------------------------------------------------------
-- confirmer_paiement : idempotente, verrou de ligne.
-- Retourne : confirme | deja_confirme | confirmation_tardive.
-- Montant ou devise incoherents : erreur 23514, rien ne change.
-- Un paiement deja echoue n'est jamais rouvert : la confirmation tardive
-- est journalisee une seule fois pour traitement manuel.
-- ---------------------------------------------------------------
create function public.confirmer_paiement(
  p_reference text,
  p_montant integer,
  p_devise text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_p public.paiements%rowtype;
begin
  select * into v_p
  from public.paiements
  where reference_fedapay = p_reference
  for update;

  if not found then
    raise exception 'Paiement inconnu' using errcode = 'P0002';
  end if;

  if p_montant is distinct from v_p.montant_fcfa
     or upper(coalesce(btrim(p_devise), '')) <> 'XOF' then
    raise exception 'Montant ou devise incoherent avec le paiement'
      using errcode = '23514';
  end if;

  if v_p.statut = 'confirme' then
    return 'deja_confirme';
  end if;

  if v_p.statut = 'echoue' then
    if not exists (
      select 1 from public.journal_admin
      where action = 'paiement_confirmation_tardive'
        and details ->> 'paiement_id' = v_p.id::text
    ) then
      insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
      values (
        null, 'paiement_confirmation_tardive', v_p.profil_id,
        jsonb_build_object(
          'paiement_id', v_p.id,
          'reference', v_p.reference_fedapay,
          'montant_fcfa', v_p.montant_fcfa
        )
      );
    end if;
    return 'confirmation_tardive';
  end if;

  if v_p.statut <> 'en_attente' then
    raise exception 'Ce paiement ne peut plus etre confirme'
      using errcode = '23514';
  end if;

  -- le trigger emet la quittance ; confirme_le est pose par la base
  update public.paiements set statut = 'confirme' where id = v_p.id;

  insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
  values (
    null, 'paiement_confirme', v_p.profil_id,
    jsonb_build_object(
      'paiement_id', v_p.id,
      'reference', v_p.reference_fedapay,
      'montant_fcfa', v_p.montant_fcfa
    )
  );

  return 'confirme';
end;
$$;

-- ---------------------------------------------------------------
-- Droits : service_role seul peut executer les deux fonctions
-- ---------------------------------------------------------------
revoke all on function public.creer_paiement_inscription(uuid)
  from public, anon, authenticated;
grant execute on function public.creer_paiement_inscription(uuid) to service_role;

revoke all on function public.confirmer_paiement(text, integer, text)
  from public, anon, authenticated;
grant execute on function public.confirmer_paiement(text, integer, text) to service_role;

-- ---------------------------------------------------------------
-- La cle de service ne touche plus ces tables directement :
-- elle passe par les deux fonctions (security definer).
-- ---------------------------------------------------------------
revoke all on public.paiements, public.compteurs_quittance from service_role;