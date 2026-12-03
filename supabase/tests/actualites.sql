-- Test de la migration 9 : actualites (mis a jour apres le lot 2 RLS)
-- Execution : Get-Content supabase\tests\actualites.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Attendu : 82 lignes "NOTICE:  OK ...", aucune ligne ECHEC / ERROR, puis ROLLBACK.

begin;

-- ---------------------------------------------------------------------------
-- Outils temporaires (disparaissent avec la transaction)
-- ---------------------------------------------------------------------------
create function pg_temp.verifie(p_nom text, p_ok boolean)
returns void language plpgsql as $$
begin
  if p_ok is true then
    raise notice 'OK %', p_nom;
  else
    raise exception 'ECHEC % : condition fausse', p_nom;
  end if;
end;
$$;

create function pg_temp.exige_erreur(p_nom text, p_sql text, p_etat text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlstate = p_etat then
      raise notice 'OK %', p_nom;
      return;
    end if;
    raise exception 'ECHEC % : etat % au lieu de % (%)', p_nom, sqlstate, p_etat, sqlerrm;
  end;
  raise exception 'ECHEC % : aucune erreur levee', p_nom;
end;
$$;

-- ---------------------------------------------------------------------------
-- 1. Fonction pure actualite_chemin_valide
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('1a texte sans chemin',
    public.actualite_chemin_valide('texte', null) is true);
  perform pg_temp.verifie('1b texte avec chemin refuse',
    public.actualite_chemin_valide('texte', 'a/b.jpg') is false);
  perform pg_temp.verifie('1c image sans chemin refusee',
    public.actualite_chemin_valide('image', null) is false);
  perform pg_temp.verifie('1d image extension en majuscules',
    public.actualite_chemin_valide('image', 'actualites/photo.JPG') is true);
  perform pg_temp.verifie('1e image avec pdf refusee',
    public.actualite_chemin_valide('image', 'actualites/a.pdf') is false);
  perform pg_temp.verifie('1f video avec chemin refuse',
    public.actualite_chemin_valide('video', 'actualites/v.mp4') is false);
  perform pg_temp.verifie('1g video sans chemin accepte',
    public.actualite_chemin_valide('video', null) is true);
  perform pg_temp.verifie('1h document pdf',
    public.actualite_chemin_valide('document', 'actualites/d.pdf') is true);
  perform pg_temp.verifie('1i document docx refuse',
    public.actualite_chemin_valide('document', 'actualites/d.docx') is false);
  perform pg_temp.verifie('1j slash initial refuse',
    public.actualite_chemin_valide('image', '/actualites/a.png') is false);
  perform pg_temp.verifie('1k point-point refuse',
    public.actualite_chemin_valide('image', 'a/../b.png') is false);
  perform pg_temp.verifie('1l antislash refuse',
    public.actualite_chemin_valide('image', 'a\b.png') is false);
  perform pg_temp.verifie('1m chemin trop court refuse',
    public.actualite_chemin_valide('image', 'jp') is false);
  perform pg_temp.verifie('1n chemin de 301 caracteres refuse',
    public.actualite_chemin_valide('image', repeat('a', 297) || '.png') is false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Insertion : publiee_le fixee par la base
-- ---------------------------------------------------------------------------
insert into public.actualites (id, rubrique, type_media, titre, contenu, publiee, publiee_le, auteur_id)
values ('00000000-0000-0000-0000-0000000000a1', 'actualite', 'texte', 'Titre A', 'Corps A',
        true, '2000-01-01', '00000000-0000-0000-0000-0000000000f1');

insert into public.actualites (id, rubrique, type_media, titre, contenu, publiee, publiee_le)
values ('00000000-0000-0000-0000-0000000000b1', 'actualite', 'texte', 'Brouillon B', 'Corps B',
        false, '2000-01-01');

insert into public.actualites (id, rubrique, type_media, titre, fichier_path)
values ('00000000-0000-0000-0000-0000000000c1', 'realisation', 'image', 'Image C', 'actualites/c.png');

do $$
begin
  perform pg_temp.verifie('2a publiee_le fixee par la base (date saisie ignoree)',
    (select publiee_le = now() from public.actualites
      where id = '00000000-0000-0000-0000-0000000000a1'));
  perform pg_temp.verifie('2b brouillon : publiee_le vide malgre la date saisie',
    (select publiee_le is null and publiee is false from public.actualites
      where id = '00000000-0000-0000-0000-0000000000b1'));
  perform pg_temp.verifie('2c realisation image inseree et publiee par defaut',
    (select publiee and publiee_le is not null from public.actualites
      where id = '00000000-0000-0000-0000-0000000000c1'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Contraintes
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.exige_erreur('3a titre vide',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu)
       values ('actualite', 'texte', '', 'x')$q$, '23514');
  perform pg_temp.exige_erreur('3b titre blanc',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu)
       values ('actualite', 'texte', '   ', 'x')$q$, '23514');
  perform pg_temp.exige_erreur('3c titre de 201 caracteres',
    format($q$insert into public.actualites (rubrique, type_media, titre, contenu)
       values ('actualite', 'texte', %L, 'x')$q$, repeat('t', 201)), '23514');
  perform pg_temp.exige_erreur('3d type texte sans contenu',
    $q$insert into public.actualites (rubrique, type_media, titre)
       values ('actualite', 'texte', 'T')$q$, '23514');
  perform pg_temp.exige_erreur('3e contenu blanc',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu)
       values ('actualite', 'texte', 'T', '   ')$q$, '23514');
  perform pg_temp.exige_erreur('3f image sans fichier',
    $q$insert into public.actualites (rubrique, type_media, titre)
       values ('actualite', 'image', 'T')$q$, '23514');
  perform pg_temp.exige_erreur('3g texte avec fichier',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu, fichier_path)
       values ('actualite', 'texte', 'T', 'x', 'actualites/a.png')$q$, '23514');
  perform pg_temp.exige_erreur('3h image avec extension pdf',
    $q$insert into public.actualites (rubrique, type_media, titre, fichier_path)
       values ('actualite', 'image', 'T', 'actualites/a.pdf')$q$, '23514');
  perform pg_temp.exige_erreur('3i rubrique inconnue',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu)
       values ('blog', 'texte', 'T', 'x')$q$, '22P02');
  perform pg_temp.exige_erreur('3j chemin avec point-point',
    $q$insert into public.actualites (rubrique, type_media, titre, fichier_path)
       values ('actualite', 'image', 'T', '../x.png')$q$, '23514');
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Immuabilite
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.exige_erreur('4a id immuable',
    $q$update public.actualites set id = gen_random_uuid()
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4b created_at immuable',
    $q$update public.actualites set created_at = '2000-01-01'
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4c auteur_id immuable',
    $q$update public.actualites set auteur_id = gen_random_uuid()
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4d rubrique immuable',
    $q$update public.actualites set rubrique = 'realisation'
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4e type_media immuable',
    $q$update public.actualites set type_media = 'document', fichier_path = 'actualites/d.pdf'
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Cycle de publication : publiee_le fixee une fois, jamais modifiee
-- ---------------------------------------------------------------------------
update public.actualites set publiee = true
 where id = '00000000-0000-0000-0000-0000000000b1';

do $$
begin
  perform pg_temp.verifie('5a publication d''un brouillon : publiee_le fixee',
    (select publiee_le is not null from public.actualites
      where id = '00000000-0000-0000-0000-0000000000b1'));
end;
$$;

update public.actualites set publiee_le = '2000-01-01'
 where id = '00000000-0000-0000-0000-0000000000b1';

do $$
begin
  perform pg_temp.verifie('5b modification manuelle de publiee_le ignoree',
    (select publiee_le = now() from public.actualites
      where id = '00000000-0000-0000-0000-0000000000b1'));
end;
$$;

update public.actualites set publiee_le = null
 where id = '00000000-0000-0000-0000-0000000000a1';

do $$
begin
  perform pg_temp.verifie('5c effacement de publiee_le ignore',
    (select publiee_le = now() from public.actualites
      where id = '00000000-0000-0000-0000-0000000000a1'));
end;
$$;

update public.actualites set publiee = false
 where id = '00000000-0000-0000-0000-0000000000a1';

do $$
begin
  perform pg_temp.verifie('5d depublication : publiee_le conservee',
    (select publiee is false and publiee_le is not null from public.actualites
      where id = '00000000-0000-0000-0000-0000000000a1'));
end;
$$;

update public.actualites set publiee = true
 where id = '00000000-0000-0000-0000-0000000000a1';

do $$
begin
  perform pg_temp.verifie('5e republication : meme publiee_le',
    (select publiee is true and publiee_le = now() from public.actualites
      where id = '00000000-0000-0000-0000-0000000000a1'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Suppression autorisee pour le proprietaire (supprimez et recreez)
-- ---------------------------------------------------------------------------
delete from public.actualites where id = '00000000-0000-0000-0000-0000000000c1';

do $$
begin
  perform pg_temp.verifie('6a suppression possible',
    not exists (select 1 from public.actualites
                 where id = '00000000-0000-0000-0000-0000000000c1'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. API : lecture ouverte (RLS), ecriture reservee a l'admin national,
--    fonctions toujours fermees (apres le lot 2 RLS)
-- ---------------------------------------------------------------------------
do $$
begin
  set local role anon;
  begin
    perform count(*) from public.actualites;
    reset role;
    raise notice 'OK 7a anon lit les colonnes publiques (lecture ouverte)';
  exception when insufficient_privilege then
    reset role;
    raise exception 'ECHEC 7a : anon devrait lire les colonnes publiques';
  end;

  set local role authenticated;
  begin
    perform count(*) from public.actualites;
    reset role;
    raise notice 'OK 7b authenticated lit actualites (lecture ouverte, filtree par RLS)';
  exception when insufficient_privilege then
    reset role;
    raise exception 'ECHEC 7b : authenticated devrait lire actualites';
  end;

  set local role anon;
  begin
    insert into public.actualites (rubrique, type_media, titre, contenu)
    values ('actualite', 'texte', 'Intrus', 'x');
    reset role;
    raise exception 'ECHEC 7c : anon insere dans actualites';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7c anon n''insere pas';
  end;

  set local role authenticated;
  begin
    insert into public.actualites (rubrique, type_media, titre, contenu)
    values ('actualite', 'texte', 'Intrus', 'x');
    reset role;
    raise exception 'ECHEC 7d : authenticated insere dans actualites';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7d authenticated n''insere pas';
  end;

  set local role anon;
  begin
    update public.actualites set titre = 'Pirate';
    reset role;
    raise exception 'ECHEC 7e : anon modifie actualites';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7e anon ne modifie pas';
  end;

  set local role authenticated;
  begin
    delete from public.actualites;
    reset role;
    raise notice 'OK 7f authenticated sans droit admin : suppression filtree par RLS';
  exception when insufficient_privilege then
    reset role;
    raise exception 'ECHEC 7f : authenticated sans droit de suppression';
  end;

  set local role anon;
  begin
    perform public.actualite_chemin_valide('texte', null);
    reset role;
    raise exception 'ECHEC 7g : anon execute actualite_chemin_valide';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7g anon n''execute pas actualite_chemin_valide';
  end;

  set local role authenticated;
  begin
    perform public.actualites_00_garde();
    reset role;
    raise exception 'ECHEC 7h : authenticated execute actualites_00_garde';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7h authenticated n''execute pas actualites_00_garde';
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Catalogue : RLS, policies, index, trigger, enums, privileges
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('8a RLS activee',
    (select relrowsecurity from pg_class
      where oid = 'public.actualites'::regclass));
  perform pg_temp.verifie('8b cinq policies',
    (select count(*) = 5 from pg_policies
      where schemaname = 'public' and tablename = 'actualites'));
  perform pg_temp.verifie('8c index des contenus publies',
    exists (select 1 from pg_indexes
             where schemaname = 'public' and indexname = 'actualites_publiees_idx'));
  perform pg_temp.verifie('8d trigger de garde present',
    exists (select 1 from pg_trigger
             where tgrelid = 'public.actualites'::regclass
               and tgname = 'actualites_00_garde' and not tgisinternal));
  perform pg_temp.verifie('8e valeurs des enums',
    (select array_agg(enumlabel::text order by enumsortorder)
       from pg_enum where enumtypid = 'public.rubrique_contenu'::regtype)
        = array['actualite', 'realisation']
    and
    (select array_agg(enumlabel::text order by enumsortorder)
       from pg_enum where enumtypid = 'public.type_media'::regtype)
        = array['texte', 'image', 'video', 'document']);
  perform pg_temp.verifie('8f droits : anon lit par colonnes sans auteur_id, authenticated complet',
    not has_table_privilege('anon', 'public.actualites', 'select,insert,update,delete')
    and has_column_privilege('anon', 'public.actualites', 'titre', 'select')
    and not has_column_privilege('anon', 'public.actualites', 'auteur_id', 'select')
    and has_table_privilege('authenticated', 'public.actualites', 'select')
    and has_table_privilege('authenticated', 'public.actualites', 'insert')
    and has_table_privilege('authenticated', 'public.actualites', 'update')
    and has_table_privilege('authenticated', 'public.actualites', 'delete'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Fonction pure actualite_video_url_valide
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('9a youtube watch accepte',
    public.actualite_video_url_valide('video', 'https://www.youtube.com/watch?v=abc123') is true);
  perform pg_temp.verifie('9b youtu.be accepte',
    public.actualite_video_url_valide('video', 'https://youtu.be/abc123') is true);
  perform pg_temp.verifie('9c player.vimeo.com accepte',
    public.actualite_video_url_valide('video', 'https://player.vimeo.com/video/123456') is true);
  perform pg_temp.verifie('9d fb.watch accepte',
    public.actualite_video_url_valide('video', 'https://fb.watch/abc123/') is true);
  perform pg_temp.verifie('9e www.facebook.com accepte',
    public.actualite_video_url_valide('video', 'https://www.facebook.com/page/videos/123') is true);
  perform pg_temp.verifie('9f schema et hote en majuscules acceptes',
    public.actualite_video_url_valide('video', 'HTTPS://WWW.YOUTUBE.COM/watch?v=x') is true);
  perform pg_temp.verifie('9g video sans lien refusee',
    public.actualite_video_url_valide('video', null) is false);
  perform pg_temp.verifie('9h texte avec lien refuse',
    public.actualite_video_url_valide('texte', 'https://youtu.be/abc') is false);
  perform pg_temp.verifie('9i image avec lien refuse',
    public.actualite_video_url_valide('image', 'https://youtu.be/abc') is false);
  perform pg_temp.verifie('9j http refuse',
    public.actualite_video_url_valide('video', 'http://youtu.be/abc') is false);
  perform pg_temp.verifie('9k hote inconnu refuse',
    public.actualite_video_url_valide('video', 'https://dailymotion.com/video/x') is false);
  perform pg_temp.verifie('9l astuce userinfo refusee',
    public.actualite_video_url_valide('video', 'https://youtube.com@evil.com/x') is false);
  perform pg_temp.verifie('9m sous-domaine non liste refuse',
    public.actualite_video_url_valide('video', 'https://evil.youtube.com/x') is false);
  perform pg_temp.verifie('9n suffixe de domaine refuse',
    public.actualite_video_url_valide('video', 'https://youtube.com.evil.com/x') is false);
  perform pg_temp.verifie('9o hote sans chemin refuse',
    public.actualite_video_url_valide('video', 'https://youtube.com') is false);
  perform pg_temp.verifie('9p espace refuse',
    public.actualite_video_url_valide('video', 'https://youtu.be/a b') is false);
  perform pg_temp.verifie('9q lien de 500 caracteres accepte',
    public.actualite_video_url_valide('video', 'https://youtu.be/' || repeat('a', 483)) is true);
  perform pg_temp.verifie('9r lien de 501 caracteres refuse',
    public.actualite_video_url_valide('video', 'https://youtu.be/' || repeat('a', 484)) is false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 10. Table : contenu video par lien
-- ---------------------------------------------------------------------------
insert into public.actualites (id, rubrique, type_media, titre, video_url)
values ('00000000-0000-0000-0000-0000000000d1', 'realisation', 'video', 'Video D',
        'https://youtu.be/abc123');

do $$
begin
  perform pg_temp.verifie('10a video avec lien inseree, sans fichier',
    (select type_media = 'video' and video_url = 'https://youtu.be/abc123'
            and fichier_path is null and publiee and publiee_le is not null
       from public.actualites
      where id = '00000000-0000-0000-0000-0000000000d1'));
  perform pg_temp.exige_erreur('10b video sans lien',
    $q$insert into public.actualites (rubrique, type_media, titre)
       values ('actualite', 'video', 'T')$q$, '23514');
  perform pg_temp.exige_erreur('10c video avec fichier',
    $q$insert into public.actualites (rubrique, type_media, titre, video_url, fichier_path)
       values ('actualite', 'video', 'T', 'https://youtu.be/abc', 'actualites/v.mp4')$q$, '23514');
  perform pg_temp.exige_erreur('10d texte avec lien',
    $q$insert into public.actualites (rubrique, type_media, titre, contenu, video_url)
       values ('actualite', 'texte', 'T', 'x', 'https://youtu.be/abc')$q$, '23514');
  perform pg_temp.exige_erreur('10e image avec lien',
    $q$insert into public.actualites (rubrique, type_media, titre, fichier_path, video_url)
       values ('actualite', 'image', 'T', 'actualites/a.png', 'https://youtu.be/abc')$q$, '23514');
  perform pg_temp.exige_erreur('10f video hote inconnu',
    $q$insert into public.actualites (rubrique, type_media, titre, video_url)
       values ('actualite', 'video', 'T', 'https://dailymotion.com/video/x')$q$, '23514');
  perform pg_temp.exige_erreur('10g modification vers http refusee',
    $q$update public.actualites set video_url = 'http://vimeo.com/123'
       where id = '00000000-0000-0000-0000-0000000000d1'$q$, '23514');
  perform pg_temp.exige_erreur('10h type video immuable',
    $q$update public.actualites set type_media = 'texte', video_url = null, contenu = 'x'
       where id = '00000000-0000-0000-0000-0000000000d1'$q$, 'P0001');
end;
$$;

update public.actualites set video_url = 'https://vimeo.com/123456'
 where id = '00000000-0000-0000-0000-0000000000d1';

do $$
begin
  perform pg_temp.verifie('10i lien modifiable',
    (select video_url = 'https://vimeo.com/123456' from public.actualites
      where id = '00000000-0000-0000-0000-0000000000d1'));
end;
$$;

do $$
begin
  perform pg_temp.verifie('10j contrainte video presente',
    exists (select 1 from pg_constraint
             where conrelid = 'public.actualites'::regclass
               and conname = 'actualites_video_coherent'));
  perform pg_temp.verifie('10k colonne video_url : lecture publique, ecriture admin seulement',
    has_column_privilege('anon', 'public.actualites', 'video_url', 'select')
    and not has_column_privilege('anon', 'public.actualites', 'video_url', 'insert,update')
    and has_column_privilege('authenticated', 'public.actualites', 'video_url', 'select')
    and has_column_privilege('authenticated', 'public.actualites', 'video_url', 'insert')
    and has_column_privilege('authenticated', 'public.actualites', 'video_url', 'update'));

  set local role anon;
  begin
    perform public.actualite_video_url_valide('texte', null);
    reset role;
    raise exception 'ECHEC 10l : anon execute actualite_video_url_valide';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 10l anon n''execute pas actualite_video_url_valide';
  end;
end;
$$;

rollback;