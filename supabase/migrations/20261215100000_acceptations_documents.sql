-- Migration 24 : acceptation des documents officiels a l'inscription
--
-- Principes
--   * A l'inscription, la personne accepte les statuts et le reglement
--     interieur. Sans cette acceptation, aucun compte ni profil n'est cree.
--   * La preuve est une ligne par document : profil, document, version, date.
--   * La verification se fait en base, dans la meme transaction que la
--     creation du profil (trigger sur auth.users) : elle ne depend pas du
--     navigateur ni du code serveur.
--   * Les versions acceptees sont lues dans les metadonnees du signUp
--     (cles statuts_version et reglement_version) et comparees a la version
--     courante de documents_versions.
--   * Aucune ecriture par l'API : seul le trigger (security definer) ecrit.
--     profils n'accorde aucun droit INSERT a anon ni a authenticated, donc
--     le trigger est le seul chemin de creation d'un profil.
--   * La petition est abandonnee a l'inscription : le bloc petition_id est
--     retire de la fonction. La page /petition et ses fonctions restent en
--     sommeil.

-------------------------------------------------------------------------------
-- 1. Versions des documents
-------------------------------------------------------------------------------

create table public.documents_versions (
  document text    not null check (document in ('statuts', 'reglement')),
  version  text    not null check (version ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  courante boolean not null default true,
  cree_le  timestamptz not null default now(),
  primary key (document, version)
);

-- Une seule version courante par document.
create unique index documents_versions_une_courante
  on public.documents_versions (document) where courante;

alter table public.documents_versions enable row level security;
revoke all on public.documents_versions from public, anon, authenticated;

comment on table public.documents_versions is
  'Versions des documents officiels (statuts, reglement) ; la version courante est celle a accepter a l''inscription. Fermee a l''API.';

insert into public.documents_versions (document, version, courante) values
  ('statuts',   '2025-05-24', true),
  ('reglement', '2025-05-24', true);

-------------------------------------------------------------------------------
-- 2. Acceptations des documents
-------------------------------------------------------------------------------

create table public.acceptations_documents (
  id         uuid primary key default gen_random_uuid(),
  profil_id  uuid not null references public.profils (id) on delete restrict,
  document   text not null,
  version    text not null,
  accepte_le timestamptz not null default now(),
  constraint acceptations_documents_version_fk
    foreign key (document, version)
    references public.documents_versions (document, version),
  constraint acceptations_documents_unique
    unique (profil_id, document, version)
);

alter table public.acceptations_documents enable row level security;
revoke all on public.acceptations_documents from public, anon, authenticated;
grant select on public.acceptations_documents to authenticated;

create policy acceptations_documents_select
  on public.acceptations_documents
  for select
  to authenticated
  using (profil_id = (select auth.uid()) or public.est_admin_national());

comment on table public.acceptations_documents is
  'Preuve d''acceptation des documents officiels : un profil, un document, une version, une date. Lecture seule par l''API (soi ou admin national) ; ecrite uniquement par le trigger d''inscription.';

-------------------------------------------------------------------------------
-- 3. Trigger d'inscription : acceptations obligatoires, sans petition
-------------------------------------------------------------------------------

create or replace function public.creer_profil_inscription()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  m          jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_doc      text;
  v_version  text;
begin
  if m ->> 'inscription' is distinct from 'true' then
    return new;
  end if;

  -- Chaque document doit etre accepte dans sa version courante.
  foreach v_doc in array array['statuts', 'reglement'] loop
    v_version := nullif(btrim(m ->> (v_doc || '_version')), '');
    if v_version is null or not exists (
      select 1
      from public.documents_versions d
      where d.document = v_doc and d.version = v_version and d.courante
    ) then
      raise exception 'Acceptation requise : document %, version courante attendue', v_doc;
    end if;
  end loop;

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

  insert into public.acceptations_documents (profil_id, document, version)
  values
    (new.id, 'statuts',   btrim(m ->> 'statuts_version')),
    (new.id, 'reglement', btrim(m ->> 'reglement_version'));

  return new;
end $$;

revoke all on function public.creer_profil_inscription() from public, anon, authenticated;

comment on function public.creer_profil_inscription() is
  'Trigger sur auth.users : cree le profil a l''inscription et enregistre l''acceptation des statuts et du reglement (versions courantes obligatoires) ; tout est annule si une acceptation manque.';
