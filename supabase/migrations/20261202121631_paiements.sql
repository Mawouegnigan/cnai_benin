-- Migration 6 : paiements
-- Contenu : types type_paiement et statut_paiement, table paiements,
--           garde-fous (cycle de vie, immuabilité), lien adhesions.paiement_id.
-- Pas de policy RLS ici : les tables restent fermées à l'API (migration RLS ultérieure).
-- Le webhook FedaPay passera côté serveur avec la clé de service, jamais depuis le navigateur.

-- ---------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------
create type public.type_paiement as enum ('inscription', 'renouvellement', 'don');
create type public.statut_paiement as enum ('en_attente', 'confirme', 'echoue', 'annule');

-- ---------------------------------------------------------------
-- Table paiements
-- Un paiement naît toujours en_attente. Il se clôture une seule fois
-- (confirme, echoue ou annule) et n'est alors plus jamais modifiable.
-- ---------------------------------------------------------------
create table public.paiements (
  id uuid primary key default gen_random_uuid(),
  type public.type_paiement not null,
  statut public.statut_paiement not null default 'en_attente',
  -- montant en FCFA, fixé par le serveur à la création (dons sans minimum, jamais nul)
  montant_fcfa integer not null check (montant_fcfa > 0),

  -- vide uniquement pour un don anonyme
  profil_id uuid references public.profils (id) on delete restrict,
  -- identité du donateur sans compte (facultative)
  donateur_nom text
    check (donateur_nom is null or char_length(btrim(donateur_nom)) between 1 and 150),
  donateur_email text
    check (donateur_email is null
           or donateur_email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),

  -- identifiant de transaction FedaPay (ou SIM-... en simulation) : clé d'idempotence
  reference_fedapay text
    check (reference_fedapay is null or char_length(btrim(reference_fedapay)) > 0),
  mode_simulation boolean not null default true,

  confirme_le timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  -- inscription et renouvellement exigent un membre ; seul un don peut être anonyme
  constraint paiements_profil_requis
    check (type = 'don' or profil_id is not null),
  -- l'identité du donateur ne sert qu'aux dons sans compte
  constraint paiements_donateur_si_anonyme
    check (profil_id is null or (donateur_nom is null and donateur_email is null)),
  -- confirme <=> date de confirmation
  constraint paiements_confirme_coherent
    check ((statut = 'confirme') = (confirme_le is not null)),
  -- un paiement confirmé a toujours sa référence (sinon pas d'idempotence possible)
  constraint paiements_confirme_a_une_reference
    check (statut <> 'confirme' or reference_fedapay is not null)
);

-- Idempotence du webhook : une référence ne peut exister qu'une fois
create unique index paiements_reference_fedapay_unique
  on public.paiements (reference_fedapay)
  where reference_fedapay is not null;

create index paiements_profil_idx on public.paiements (profil_id, created_at desc);
create index paiements_statut_idx on public.paiements (statut, created_at desc);

create trigger trg_paiements_updated_at
  before update on public.paiements
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- Garde-fous : cycle de vie et immuabilité
-- Valables pour tout le monde, y compris le propriétaire de la base.
-- Préfixe 00 : s'exécute avant les autres triggers BEFORE.
-- ---------------------------------------------------------------
create function public.paiements_garde()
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

create trigger paiements_00_garde
  before insert or update or delete on public.paiements
  for each row execute function public.paiements_garde();

-- ---------------------------------------------------------------
-- Lien adhésion <- paiement
-- L'adhésion démarre à la validation de la carte, après le paiement :
-- le lien est donc porté par adhesions (le paiement confirmé reste figé).
-- ---------------------------------------------------------------
alter table public.adhesions
  add column paiement_id uuid unique references public.paiements (id) on delete restrict;

create function public.adhesions_verifier_paiement()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_paiement public.paiements%rowtype;
begin
  -- le lien, une fois posé, ne change plus
  if tg_op = 'UPDATE'
     and old.paiement_id is not null
     and new.paiement_id is distinct from old.paiement_id then
    raise exception 'Le paiement d''une adhésion est immuable'
      using errcode = '23514';
  end if;

  if new.paiement_id is null then
    return new;
  end if;

  select * into v_paiement
  from public.paiements
  where id = new.paiement_id;

  if v_paiement.statut is distinct from 'confirme' then
    raise exception 'Le paiement de l''adhésion doit être confirmé'
      using errcode = '23514';
  end if;

  if v_paiement.profil_id is distinct from new.profil_id then
    raise exception 'Le paiement n''appartient pas à ce membre'
      using errcode = '23514';
  end if;

  if v_paiement.type::text is distinct from new.type::text then
    raise exception 'Le type du paiement ne correspond pas au type de l''adhésion'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

revoke all on function public.adhesions_verifier_paiement() from public, anon, authenticated;

create trigger adhesions_00_verifier_paiement
  before insert or update on public.adhesions
  for each row execute function public.adhesions_verifier_paiement();

-- ---------------------------------------------------------------
-- Sécurité : RLS activée, aucun accès API tant que les policies n'existent pas
-- ---------------------------------------------------------------
alter table public.paiements enable row level security;

revoke all on public.paiements from anon, authenticated;