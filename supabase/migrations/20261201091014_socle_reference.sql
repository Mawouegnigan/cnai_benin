-- Migration 1 : socle et données de référence
-- Contenu : types, fonction updated_at, tables departements, communes, postes, parametres.
-- Les règles RLS d'écriture (admins) viennent dans une migration ultérieure.

-- ---------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------
create type public.role_type as enum ('admin_national', 'admin_departement', 'membre');
create type public.niveau_bureau as enum ('departemental', 'national');

-- ---------------------------------------------------------------
-- Fonction utilitaire : mise à jour automatique de updated_at
-- ---------------------------------------------------------------
create function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------
-- departements : 12 départements du Bénin
-- code = 3 lettres majuscules, utilisé dans le matricule CNAI-{CODE}-{NNNN}
-- ---------------------------------------------------------------
create table public.departements (
  id smallint generated always as identity primary key,
  code text not null unique check (code ~ '^[A-Z]{3}$'),
  nom text not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger trg_departements_updated_at
  before update on public.departements
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- communes : 77 communes, rattachées à un département
-- ---------------------------------------------------------------
create table public.communes (
  id smallint generated always as identity primary key,
  departement_id smallint not null references public.departements (id) on delete restrict,
  nom text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (departement_id, nom)
);

create trigger trg_communes_updated_at
  before update on public.communes
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- postes : postes de bureau (liste provisoire, à remplacer par celle du client)
-- confere_pouvoir : un mandat sur ce poste donne un rôle admin
--   (niveau national -> admin_national, niveau départemental -> admin_departement)
-- ---------------------------------------------------------------
create table public.postes (
  id smallint generated always as identity primary key,
  libelle text not null unique,
  niveaux public.niveau_bureau[] not null
    default array['departemental', 'national']::public.niveau_bureau[]
    check (cardinality(niveaux) > 0),
  ordre smallint not null default 0,
  confere_pouvoir boolean not null default false,
  actif boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger trg_postes_updated_at
  before update on public.postes
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- parametres : réglages de l'application (montant d'inscription, mode simulation...)
-- Ne jamais y stocker de secret (clés API, mots de passe).
-- publique = visible par les visiteurs non connectés.
-- ---------------------------------------------------------------
create table public.parametres (
  cle text primary key check (cle ~ '^[a-z][a-z0-9_]*$'),
  valeur jsonb not null,
  description text,
  publique boolean not null default true,
  updated_at timestamptz not null default now()
);

create trigger trg_parametres_updated_at
  before update on public.parametres
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- Sécurité : RLS activée, lecture seule pour le public
-- (l'écriture se fera plus tard via des policies réservées aux admins)
-- ---------------------------------------------------------------
alter table public.departements enable row level security;
alter table public.communes enable row level security;
alter table public.postes enable row level security;
alter table public.parametres enable row level security;

revoke all on public.departements, public.communes, public.postes, public.parametres
  from anon, authenticated;
grant select on public.departements, public.communes, public.postes, public.parametres
  to anon, authenticated;

create policy departements_lecture_publique on public.departements
  for select to anon, authenticated using (true);

create policy communes_lecture_publique on public.communes
  for select to anon, authenticated using (true);

create policy postes_lecture_publique on public.postes
  for select to anon, authenticated using (true);

create policy parametres_lecture_publique on public.parametres
  for select to anon, authenticated using (publique);