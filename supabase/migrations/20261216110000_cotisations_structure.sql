-- Migration 27 : cotisations mensuelles (structure)
-- Contenu : parametres, colonne paiements.nb_mois, garde des paiements mise a jour,
--           table cotisations (mois couverts), enregistrement des mois a la confirmation.
-- Les fonctions de creation de paiement, la situation du membre et le renouvellement
-- de la carte viennent a la migration 28.
-- Pas de policy RLS : la table cotisations reste fermee a l'API.

-- ---------------------------------------------------------------
-- Parametres
-- montant_inscription_fcfa reste le montant de l'adhesion seule (payee une fois).
-- ---------------------------------------------------------------
insert into public.parametres (cle, valeur, description, publique) values
  ('cotisation_mensuelle_fcfa', '500'::jsonb,
   'Cotisation mensuelle obligatoire, en FCFA (art. 47 des statuts)', true),
  ('mois_avance_max', '12'::jsonb,
   'Nombre maximal de mois payables d''avance en un seul paiement', true),
  ('seuil_retard_mois', '2'::jsonb,
   'Nombre de mois impayes a partir duquel un membre est en retard', false),
  ('seuil_retard_prolonge_mois', '6'::jsonb,
   'Nombre de mois impayes a partir duquel le retard est prolonge', false),
  ('perte_membre_actif_mois', '12'::jsonb,
   'Mois impayes consecutifs entrainant la perte de la qualite de membre actif (art. 59)', false),
  ('delai_renouvellement_jours', '30'::jsonb,
   'Nombre de jours avant l''echeance de la carte ou le renouvellement est ouvert', true);

-- ---------------------------------------------------------------
-- paiements.nb_mois : nombre de mois de cotisation couverts par le paiement
-- Obligatoire pour une cotisation, facultatif pour une inscription (vide = 1 mois),
-- interdit pour les autres types.
-- ---------------------------------------------------------------
alter table public.paiements
  add column nb_mois smallint
    check (nb_mois is null or nb_mois > 0);

alter table public.paiements
  add constraint paiements_nb_mois_coherent
  check (
    case type
      when 'cotisation' then nb_mois is not null
      when 'inscription' then true
      else nb_mois is null
    end
  );

-- ---------------------------------------------------------------
-- Garde des paiements : meme fonction qu'a la migration 6,
-- avec nb_mois parmi les champs immuables.
-- ---------------------------------------------------------------
create or replace function public.paiements_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.statut <> 'en_attente' or new.confirme_le is not null then
      raise exception 'Un paiement est toujours créé en attente'
        using errcode = '23514';
    end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    raise exception 'Un paiement ne se supprime pas : il s''annule'
      using errcode = '23514';
  end if;

  -- UPDATE : un paiement clôturé est figé
  if old.statut <> 'en_attente' then
    raise exception 'Un paiement clôturé n''est plus modifiable'
      using errcode = '23514';
  end if;

  if new.id is distinct from old.id
     or new.type is distinct from old.type
     or new.montant_fcfa is distinct from old.montant_fcfa
     or new.nb_mois is distinct from old.nb_mois
     or new.profil_id is distinct from old.profil_id
     or new.donateur_nom is distinct from old.donateur_nom
     or new.donateur_email is distinct from old.donateur_email
     or new.mode_simulation is distinct from old.mode_simulation
     or new.created_at is distinct from old.created_at then
    raise exception 'Le type, le montant, le payeur et le mode d''un paiement sont immuables'
      using errcode = '23514';
  end if;

  -- la référence peut être posée une fois, jamais changée
  if old.reference_fedapay is not null
     and new.reference_fedapay is distinct from old.reference_fedapay then
    raise exception 'La référence du paiement est immuable'
      using errcode = '23514';
  end if;

  -- la date de confirmation n'est jamais saisie
  if new.statut = 'confirme' then
    new.confirme_le := now();
  end if;

  return new;
end;
$$;

revoke all on function public.paiements_garde() from public, anon, authenticated;

-- ---------------------------------------------------------------
-- Table cotisations : un mois couvert par membre, relie au paiement qui l'a couvert.
-- mois = premier jour du mois. Jamais modifiee ni supprimee.
-- ---------------------------------------------------------------
create table public.cotisations (
  id uuid primary key default gen_random_uuid(),
  profil_id uuid not null references public.profils (id) on delete restrict,
  mois date not null,
  paiement_id uuid not null references public.paiements (id) on delete restrict,
  created_at timestamptz not null default now(),

  constraint cotisations_mois_debut_de_mois check (extract(day from mois) = 1),
  constraint cotisations_un_par_mois unique (profil_id, mois)
);

create index cotisations_paiement_idx on public.cotisations (paiement_id);

-- Garde : insertion cohérente avec le paiement, aucune modification, aucune suppression.
create function public.cotisations_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_paiement public.paiements%rowtype;
begin
  if tg_op <> 'INSERT' then
    raise exception 'Une cotisation enregistrée ne se modifie pas'
      using errcode = '23514';
  end if;

  select * into v_paiement
  from public.paiements
  where id = new.paiement_id;

  if v_paiement.statut is distinct from 'confirme' then
    raise exception 'Une cotisation exige un paiement confirmé'
      using errcode = '23514';
  end if;

  if v_paiement.profil_id is distinct from new.profil_id then
    raise exception 'Le paiement n''appartient pas à ce membre'
      using errcode = '23514';
  end if;

  if v_paiement.type not in ('inscription', 'cotisation') then
    raise exception 'Ce type de paiement ne couvre aucun mois de cotisation'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

revoke all on function public.cotisations_garde() from public, anon, authenticated;

create trigger cotisations_00_garde
  before insert or update or delete on public.cotisations
  for each row execute function public.cotisations_garde();

-- ---------------------------------------------------------------
-- Enregistrement des mois couverts, dans la transaction de confirmation du paiement.
-- Premier mois : le mois qui suit le dernier mois couvert du membre ;
-- sans aucun mois couvert, le mois de la confirmation (fuseau Africa/Porto-Novo).
-- Une inscription couvre nb_mois mois, ou 1 mois si nb_mois est vide.
-- ---------------------------------------------------------------
create function public.paiements_enregistrer_cotisations()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_nb integer;
  v_dernier date;
  v_debut date;
begin
  v_nb := coalesce(new.nb_mois, 1);

  select max(c.mois) into v_dernier
  from public.cotisations c
  where c.profil_id = new.profil_id;

  if v_dernier is null then
    v_debut := date_trunc('month', new.confirme_le at time zone 'Africa/Porto-Novo')::date;
  else
    v_debut := (v_dernier + interval '1 month')::date;
  end if;

  insert into public.cotisations (profil_id, mois, paiement_id)
  select new.profil_id,
         (v_debut + make_interval(months => g))::date,
         new.id
  from generate_series(0, v_nb - 1) as g;

  return new;
end;
$$;

revoke all on function public.paiements_enregistrer_cotisations() from public, anon, authenticated;

create trigger paiements_zz_enregistrer_cotisations
  after update on public.paiements
  for each row
  when (old.statut is distinct from new.statut
        and new.statut = 'confirme'
        and new.type in ('inscription', 'cotisation'))
  execute function public.paiements_enregistrer_cotisations();

-- ---------------------------------------------------------------
-- Sécurité : RLS activée, aucun accès API tant que les policies n'existent pas.
-- La clé de service ne touche pas la table : tout passe par les fonctions.
-- ---------------------------------------------------------------
alter table public.cotisations enable row level security;

revoke all on public.cotisations from anon, authenticated, service_role;
