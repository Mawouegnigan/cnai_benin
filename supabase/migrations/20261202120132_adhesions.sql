-- Migration 5 : adhesions
-- Une ligne par membre et par annee d'adhesion.
-- Duree : parametres.duree_adhesion_mois (12), a compter de la validation de la carte.
-- Le lien avec le paiement est porte par paiements.adhesion_id (migration suivante).
-- Pas de policy RLS ici : la table reste fermee a l'API.

-- ---------------------------------------------------------------
-- Type
-- ---------------------------------------------------------------
create type public.type_adhesion as enum ('inscription', 'renouvellement');

-- ---------------------------------------------------------------
-- Table adhesions
-- ---------------------------------------------------------------
create table public.adhesions (
  id uuid primary key default gen_random_uuid(),
  profil_id uuid not null references public.profils (id) on delete restrict,
  type public.type_adhesion not null,
  date_debut date not null,
  -- date_fin est calculee par le trigger si elle n'est pas fournie
  date_fin date not null,
  -- montant paye (FCFA), fige a la creation
  montant_fcfa integer not null check (montant_fcfa >= 0),
  -- annee de depart de la periode, deduite de date_debut (jamais saisie)
  annee smallint generated always as (extract(year from date_debut)::smallint) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint adhesions_dates_coherentes check (date_fin > date_debut),
  constraint adhesions_une_par_annee unique (profil_id, annee)
);

create index adhesions_profil_idx on public.adhesions (profil_id, date_fin desc);

create trigger trg_adhesions_updated_at
  before update on public.adhesions
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- date_fin = date_debut + duree_adhesion_mois (12 par defaut)
-- ---------------------------------------------------------------
create function public.adhesions_calculer_fin()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mois integer;
begin
  select (p.valeur #>> '{}')::integer into v_mois
  from public.parametres p
  where p.cle = 'duree_adhesion_mois';

  new.date_fin := (new.date_debut + make_interval(months => coalesce(v_mois, 12)))::date;
  return new;
end;
$$;

revoke all on function public.adhesions_calculer_fin() from public, anon, authenticated;

-- date_fin n'est jamais saisie : elle est toujours calculee a l'insertion
create trigger trg_adhesions_calculer_fin
  before insert on public.adhesions
  for each row execute function public.adhesions_calculer_fin();

-- ---------------------------------------------------------------
-- Securite : RLS activee, aucun acces API tant que les policies n'existent pas
-- ---------------------------------------------------------------
alter table public.adhesions enable row level security;

revoke all on public.adhesions from anon, authenticated;