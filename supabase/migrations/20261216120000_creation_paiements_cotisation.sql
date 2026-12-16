-- Migration 28 : creation des paiements (inscription et cotisation)
-- Contenu : creer_paiement_inscription remplacee (adhesion + 1 mois de cotisation, nb_mois = 1),
--           creer_paiement_cotisation (nouvelle, de 1 a 12 mois).
-- confirmer_paiement ne change pas : la confirmation enregistre les mois couverts (migration 27).
-- Les deux fonctions sont SECURITY DEFINER, search_path vide, executables par service_role seul.
-- Un seul paiement en attente par membre (index de la migration 20) : verrou commun aux deux
-- fonctions. Pas de table, pas de policy RLS ici.

-- ---------------------------------------------------------------
-- creer_paiement_inscription : idempotente (comme a la migration 20).
-- Montant = montant_inscription_fcfa (adhesion, payee une fois)
--         + cotisation_mensuelle_fcfa x 1 mois (premier mois couvert).
-- Paiement en attente recent : renvoie sa reference.
-- Paiement en attente expire : il passe a echoue (journal paiement_expire),
-- puis un nouveau paiement est cree.
-- Un paiement en attente d'un autre type que l'inscription est refuse.
-- ---------------------------------------------------------------
create or replace function public.creer_paiement_inscription(p_profil uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_adhesion integer;
  v_cotisation integer;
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

  -- serialise les appels simultanes pour un meme membre (verrou commun aux deux fonctions)
  perform pg_advisory_xact_lock(
    hashtextextended('paiement:' || p_profil::text, 0));

  if exists (
    select 1 from public.paiements
    where profil_id = p_profil and type = 'inscription' and statut = 'confirme'
  ) then
    raise exception 'L''inscription est deja payee' using errcode = '23514';
  end if;

  select (valeur #>> '{}')::integer into v_adhesion
  from public.parametres where cle = 'montant_inscription_fcfa';
  select (valeur #>> '{}')::integer into v_cotisation
  from public.parametres where cle = 'cotisation_mensuelle_fcfa';
  select (valeur #>> '{}')::integer into v_delai
  from public.parametres where cle = 'delai_paiement_attente_minutes';
  select (valeur #>> '{}')::boolean into v_simulation
  from public.parametres where cle = 'paiement_mode_simulation';

  if v_adhesion is null or v_adhesion <= 0
     or v_cotisation is null or v_cotisation <= 0
     or v_delai is null or v_delai < 0
     or v_simulation is null then
    raise exception 'Parametres de paiement invalides' using errcode = '55000';
  end if;

  v_montant := v_adhesion + v_cotisation;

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

  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
  values ('inscription', v_montant, p_profil, v_reference, v_simulation, 1);

  return v_reference;
end;
$$;

-- ---------------------------------------------------------------
-- creer_paiement_cotisation : cotisation de p_nb_mois mois (de 1 a mois_avance_max).
-- Montant = cotisation_mensuelle_fcfa x p_nb_mois, calcule ici, jamais par l'appelant.
-- Membre valide ou suspendu seulement (un suspendu paie ses arrieres).
-- Premier mois couvert : le mois qui suit le dernier mois couvert (comme le trigger de
-- confirmation) ; le dernier mois couvert ne depasse jamais le mois courant
-- + mois_avance_max (fuseau Africa/Porto-Novo).
-- Paiement en attente recent avec le meme nombre de mois : renvoie sa reference.
-- Paiement en attente recent avec un autre nombre de mois, ou expire : il passe a echoue
-- (journal paiement_expire, avec le motif), puis un nouveau paiement est cree. Une
-- confirmation tardive de l'ancien est ensuite journalisee par confirmer_paiement.
-- Un paiement en attente d'un autre type que la cotisation est refuse.
-- ---------------------------------------------------------------
create function public.creer_paiement_cotisation(p_profil uuid, p_nb_mois integer)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_statut public.statut_membre;
  v_cotisation integer;
  v_avance_max integer;
  v_delai integer;
  v_simulation boolean;
  v_mois_courant date;
  v_dernier date;
  v_debut date;
  v_fin date;
  v_recent boolean;
  v_exist public.paiements%rowtype;
  v_reference text;
begin
  if p_profil is null then
    raise exception 'Membre introuvable' using errcode = 'P0002';
  end if;

  -- serialise les appels simultanes pour un meme membre (verrou commun aux deux fonctions)
  perform pg_advisory_xact_lock(
    hashtextextended('paiement:' || p_profil::text, 0));

  select statut into v_statut from public.profils where id = p_profil;
  if not found then
    raise exception 'Membre introuvable' using errcode = 'P0002';
  end if;

  if p_nb_mois is null or p_nb_mois < 1 then
    raise exception 'Nombre de mois invalide' using errcode = '22023';
  end if;

  select (valeur #>> '{}')::integer into v_cotisation
  from public.parametres where cle = 'cotisation_mensuelle_fcfa';
  select (valeur #>> '{}')::integer into v_avance_max
  from public.parametres where cle = 'mois_avance_max';
  select (valeur #>> '{}')::integer into v_delai
  from public.parametres where cle = 'delai_paiement_attente_minutes';
  select (valeur #>> '{}')::boolean into v_simulation
  from public.parametres where cle = 'paiement_mode_simulation';

  if v_cotisation is null or v_cotisation <= 0
     or v_avance_max is null or v_avance_max <= 0
     or v_delai is null or v_delai < 0
     or v_simulation is null then
    raise exception 'Parametres de paiement invalides' using errcode = '55000';
  end if;

  if p_nb_mois > v_avance_max then
    raise exception 'Trop de mois pour un seul paiement' using errcode = '23514';
  end if;

  if v_statut not in ('valide', 'suspendu') then
    raise exception 'Ce membre ne peut pas payer de cotisation' using errcode = '23514';
  end if;

  v_mois_courant := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;

  select max(mois) into v_dernier
  from public.cotisations
  where profil_id = p_profil;

  if v_dernier is null then
    v_debut := v_mois_courant;
  else
    v_debut := (v_dernier + interval '1 month')::date;
  end if;

  v_fin := (v_debut + make_interval(months => p_nb_mois - 1))::date;

  if v_fin > (v_mois_courant + make_interval(months => v_avance_max))::date then
    raise exception 'Les mois demandes depassent le maximum payable d''avance'
      using errcode = '23514';
  end if;

  select * into v_exist
  from public.paiements
  where profil_id = p_profil and statut = 'en_attente'
  for update;

  if found then
    if v_exist.type <> 'cotisation' then
      raise exception 'Un autre paiement est deja en attente pour ce membre'
        using errcode = '23514';
    end if;

    v_recent := v_exist.reference_fedapay is not null
      and v_exist.created_at > now() - make_interval(mins => v_delai);

    if v_recent and v_exist.nb_mois = p_nb_mois then
      return v_exist.reference_fedapay;
    end if;

    update public.paiements set statut = 'echoue' where id = v_exist.id;

    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      null, 'paiement_expire', p_profil,
      jsonb_build_object(
        'paiement_id', v_exist.id,
        'reference', v_exist.reference_fedapay,
        'montant_fcfa', v_exist.montant_fcfa,
        'motif', case when v_recent then 'remplace' else 'expire' end
      )
    );
  end if;

  v_reference := case when v_simulation then 'SIM-' else 'CNAI-' end
    || upper(replace(gen_random_uuid()::text, '-', ''));

  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
  values ('cotisation', v_cotisation * p_nb_mois, p_profil, v_reference, v_simulation, p_nb_mois);

  return v_reference;
end;
$$;

-- ---------------------------------------------------------------
-- Droits : service_role seul peut executer les deux fonctions
-- ---------------------------------------------------------------
revoke all on function public.creer_paiement_inscription(uuid)
  from public, anon, authenticated;
grant execute on function public.creer_paiement_inscription(uuid) to service_role;

revoke all on function public.creer_paiement_cotisation(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.creer_paiement_cotisation(uuid, integer) to service_role;
