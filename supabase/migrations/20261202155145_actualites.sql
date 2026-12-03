-- Migration 9 : actualites (actualites ET realisations, contenu mediatique du site public)
-- Principes : regles imposees en base (contraintes + trigger de garde, valables pour
-- tout le monde, y compris le proprietaire de la base). Table fermee a l'API tant que
-- la migration RLS dediee n'existe pas. Seul l'admin national ecrira (regle appliquee
-- cote serveur et dans la migration RLS, pas dans cette table).

-- ---------------------------------------------------------------------------
-- 1. Types
-- ---------------------------------------------------------------------------
create type public.rubrique_contenu as enum ('actualite', 'realisation');
create type public.type_media as enum ('texte', 'image', 'video', 'document');

-- ---------------------------------------------------------------------------
-- 2. Fonction pure : le chemin du fichier est-il valide pour ce type ?
--    Memes extensions que l'ancien site : image (jpg, jpeg, png, gif, webp),
--    video (mp4, webm, ogg), document (pdf uniquement).
--    Chemin relatif au bucket : pas de slash initial, pas de "..", pas de "\".
-- ---------------------------------------------------------------------------
create function public.actualite_chemin_valide(p_type public.type_media, p_chemin text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p_type = 'texte' then p_chemin is null
    when p_chemin is null then false
    else
      length(p_chemin) between 3 and 300
      and p_chemin !~ '^/'
      and p_chemin !~ '\.\.'
      and p_chemin !~ '\\'
      and case p_type
            when 'image'    then lower(p_chemin) ~ '\.(jpg|jpeg|png|gif|webp)$'
            when 'video'    then lower(p_chemin) ~ '\.(mp4|webm|ogg)$'
            when 'document' then lower(p_chemin) ~ '\.pdf$'
            else false
          end
  end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Table actualites
-- ---------------------------------------------------------------------------
create table public.actualites (
  id            uuid primary key default gen_random_uuid(),
  rubrique      public.rubrique_contenu not null,
  type_media    public.type_media not null,
  titre         text not null check (length(btrim(titre)) between 1 and 200),
  contenu       text check (contenu is null or length(btrim(contenu)) > 0),
  fichier_path  text,
  publiee       boolean not null default true,
  publiee_le    timestamptz,
  auteur_id     uuid,          -- pas de cle etrangere : le contenu survit a la suppression d'un profil
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  -- type texte : pas de fichier ; sinon fichier obligatoire, extension coherente avec le type
  constraint actualites_fichier_coherent
    check (public.actualite_chemin_valide(type_media, fichier_path)),
  -- un contenu de type texte exige un texte
  constraint actualites_texte_exige_contenu
    check (type_media <> 'texte' or contenu is not null),
  -- une actualite publiee a toujours une date de publication
  constraint actualites_publiee_date
    check (not publiee or publiee_le is not null)
);

comment on table public.actualites is
  'Contenu mediatique du site public (actualites et realisations). Ecriture reservee a l''admin national (serveur + RLS). Rubrique et type de media immuables.';

create index actualites_publiees_idx
  on public.actualites (rubrique, publiee_le desc)
  where publiee;

create trigger trg_actualites_updated_at
  before update on public.actualites
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- 4. Garde (valable pour tout le monde)
-- ---------------------------------------------------------------------------
create function public.actualites_00_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    -- publiee_le est fixee par la base a la publication
    if new.publiee then
      new.publiee_le := now();
    else
      new.publiee_le := null;
    end if;
    return new;
  end if;

  -- UPDATE
  if new.id is distinct from old.id
     or new.created_at is distinct from old.created_at
     or new.auteur_id is distinct from old.auteur_id then
    raise exception 'id, created_at et auteur_id d''une actualite sont immuables'
      using errcode = 'P0001';
  end if;

  if new.rubrique is distinct from old.rubrique then
    raise exception 'La rubrique d''un contenu ne change pas (supprimez et recreez)'
      using errcode = 'P0001';
  end if;

  if new.type_media is distinct from old.type_media then
    raise exception 'Le type de media d''un contenu ne change pas (supprimez et recreez)'
      using errcode = 'P0001';
  end if;

  -- publiee_le : fixee a la premiere publication, jamais modifiee ensuite
  if old.publiee_le is not null then
    new.publiee_le := old.publiee_le;
  elsif new.publiee then
    new.publiee_le := now();
  else
    new.publiee_le := null;
  end if;

  return new;
end;
$$;

create trigger actualites_00_garde
  before insert or update on public.actualites
  for each row execute function public.actualites_00_garde();

-- ---------------------------------------------------------------------------
-- 5. Securite : table fermee a l'API (RLS sans policy, droits revoques)
-- ---------------------------------------------------------------------------
alter table public.actualites enable row level security;

revoke all on public.actualites from public, anon, authenticated;

revoke all on function public.actualites_00_garde() from public, anon, authenticated;
revoke all on function public.actualite_chemin_valide(public.type_media, text)
  from public, anon, authenticated;