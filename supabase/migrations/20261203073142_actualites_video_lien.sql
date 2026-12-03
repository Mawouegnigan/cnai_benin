-- Migration 12 : actualites, video par lien externe (decision du 3 dec.)
-- Une video n'est plus televersee : un contenu de type video porte un lien https vers
-- une plateforme de la liste fermee ci-dessous (YouTube, Vimeo, Facebook). Le fichier
-- (fichier_path) reste reserve aux types image et document.
-- La table est vide a ce stade : aucune donnee existante a convertir.

-- 1. Colonne du lien
alter table public.actualites add column video_url text;

comment on column public.actualites.video_url is
  'Lien https vers une video hebergee (YouTube, Vimeo, Facebook). Obligatoire pour le type video, vide sinon.';

-- 2. Le type video n'a plus de fichier : comme le type texte, le chemin doit etre vide
create or replace function public.actualite_chemin_valide(p_type public.type_media, p_chemin text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p_type in ('texte', 'video') then p_chemin is null
    when p_chemin is null then false
    else
      length(p_chemin) between 3 and 300
      and p_chemin !~ '^/'
      and p_chemin !~ '\.\.'
      and p_chemin !~ '\\'
      and case p_type
            when 'image'    then lower(p_chemin) ~ '\.(jpg|jpeg|png|gif|webp)$'
            when 'document' then lower(p_chemin) ~ '\.pdf$'
            else false
          end
  end;
$$;

-- 3. Fonction pure : le lien est-il valide pour ce type ?
--    Type video : https uniquement, hote dans la liste fermee, 500 caracteres au
--    maximum, ni espace ni antislash. Autres types : le lien doit etre vide.
create function public.actualite_video_url_valide(p_type public.type_media, p_url text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p_type <> 'video' then p_url is null
    when p_url is null then false
    else
      length(p_url) <= 500
      and p_url !~ '\s'
      and p_url !~ '\\'
      and p_url ~* '^https://(youtube\.com|www\.youtube\.com|m\.youtube\.com|youtu\.be|vimeo\.com|www\.vimeo\.com|player\.vimeo\.com|facebook\.com|www\.facebook\.com|fb\.watch)/.+'
  end;
$$;

-- 4. Contrainte de coherence entre type et lien
alter table public.actualites
  add constraint actualites_video_coherent
  check (public.actualite_video_url_valide(type_media, video_url));

-- 5. Securite : fonctions fermees a l'API
revoke all on function public.actualite_video_url_valide(public.type_media, text)
  from public, anon, authenticated;
revoke all on function public.actualite_chemin_valide(public.type_media, text)
  from public, anon, authenticated;