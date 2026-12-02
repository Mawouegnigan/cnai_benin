-- Migration 2 : profils et matricule
-- Contenu : type statut_membre, table profils, compteurs_matricule,
--           attribution automatique et immuabilité du matricule.
-- Pas de policy RLS ici : les tables restent fermées à l'API (migration RLS ultérieure).

-- ---------------------------------------------------------------
-- Type
-- ---------------------------------------------------------------
create type public.statut_membre as enum ('en_attente', 'valide', 'rejete', 'suspendu');

-- ---------------------------------------------------------------
-- communes : clé composite pour garantir la cohérence commune / département
-- ---------------------------------------------------------------
alter table public.communes
  add constraint communes_id_departement_unique unique (id, departement_id);

-- ---------------------------------------------------------------
-- profils : un profil par membre, lié à la connexion Supabase (auth.users)
-- ---------------------------------------------------------------
create table public.profils (
  id uuid primary key references auth.users (id) on delete restrict,

  nom text not null check (char_length(btrim(nom)) between 1 and 100),
  prenom text not null check (char_length(btrim(prenom)) between 1 and 100),
  email text not null
    check (email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  telephone text not null check (telephone ~ '^01[0-9]{8}$'),
  profession text,
  etablissement text,

  departement_id smallint not null,
  commune_id smallint not null,

  photo_path text,
  signature_path text,

  statut public.statut_membre not null default 'en_attente',
  role public.role_type not null default 'membre',
  perimetre_departement_id smallint references public.departements (id),

  matricule text,
  valide_le timestamptz,
  valide_par uuid references public.profils (id) on delete restrict,
  motif_rejet text,
  notes_admin text,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint profils_telephone_unique unique (telephone),
  constraint profils_commune_departement_fk
    foreign key (commune_id, departement_id)
    references public.communes (id, departement_id),
  constraint profils_matricule_format
    check (matricule is null or matricule ~ '^CNAI-[A-Z]{3}-[0-9]{4,}$'),
  -- un matricule existe si et seulement si le membre a été validé un jour
  constraint profils_statut_matricule_coherent
    check ((statut in ('valide', 'suspendu')) = (matricule is not null)),
  constraint profils_valide_a_une_date
    check (statut <> 'valide' or valide_le is not null),
  -- un périmètre est défini si et seulement si le rôle est admin_departement
  constraint profils_role_perimetre_coherent
    check ((role = 'admin_departement') = (perimetre_departement_id is not null))
);

create unique index profils_email_unique on public.profils (lower(email));
create unique index profils_matricule_unique on public.profils (matricule)
  where matricule is not null;
create index profils_departement_statut_idx on public.profils (departement_id, statut);

create trigger trg_profils_updated_at
  before update on public.profils
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- compteurs_matricule : UN SEUL compteur national (une seule ligne, id = 1)
-- Le numéro ne repart pas à 1 par département.
-- ---------------------------------------------------------------
create table public.compteurs_matricule (
  id smallint primary key default 1 check (id = 1),
  dernier_numero integer not null default 0 check (dernier_numero >= 0)
);

insert into public.compteurs_matricule (id, dernier_numero) values (1, 0);

-- ---------------------------------------------------------------
-- Matricule : attribué à la validation, jamais saisi, jamais modifié
-- Format : CNAI-{CODE_DEPT}-{NNNN}, NNNN = numéro du compteur national
-- (4 chiffres minimum, jamais tronqué au-delà de 9999).
-- L'UPDATE verrouille l'unique ligne du compteur : deux validations
-- simultanées ne peuvent pas obtenir le même numéro. Si la transaction
-- échoue, le compteur revient en arrière avec elle (pas de trou).
-- ---------------------------------------------------------------
create function public.profils_gerer_matricule()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
  v_numero integer;
begin
  if old.matricule is not null then
    if new.matricule is distinct from old.matricule then
      raise exception 'Le matricule est immuable' using errcode = '23514';
    end if;
    return new;
  end if;

  if new.matricule is not null then
    raise exception 'Le matricule est attribué automatiquement à la validation'
      using errcode = '23514';
  end if;

  if new.statut = 'valide' then
    select code into v_code
    from public.departements
    where id = new.departement_id;

    update public.compteurs_matricule
    set dernier_numero = dernier_numero + 1
    where id = 1
    returning dernier_numero into v_numero;

    new.matricule := 'CNAI-' || v_code || '-' || lpad(v_numero::text, 4, '0');
    new.valide_le := coalesce(new.valide_le, now());
  end if;

  return new;
end;
$$;

revoke all on function public.profils_gerer_matricule() from public, anon, authenticated;

create trigger trg_profils_matricule
  before update on public.profils
  for each row execute function public.profils_gerer_matricule();

-- ---------------------------------------------------------------
-- Sécurité : RLS activée, aucun accès API tant que les policies n'existent pas
-- ---------------------------------------------------------------
alter table public.profils enable row level security;
alter table public.compteurs_matricule enable row level security;

revoke all on public.profils, public.compteurs_matricule from anon, authenticated;