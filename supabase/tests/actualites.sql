-- Test de la migration 9 : actualites
-- Execution : Get-Content supabase\tests\actualites.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Attendu : 52 lignes "NOTICE:  OK ...", aucune ligne ECHEC / ERROR, puis ROLLBACK.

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
  perform pg_temp.verifie('1f video mp4',
    public.actualite_chemin_valide('video', 'actualites/v.mp4') is true);
  perform pg_temp.verifie('1g video mov refusee',
    public.actualite_chemin_valide('video', 'actualites/v.mov') is false);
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
-- 7. Table et fonctions fermees a l'API
-- ---------------------------------------------------------------------------
do $$
begin
  set local role anon;
  begin
    perform count(*) from public.actualites;
    reset role;
    raise exception 'ECHEC 7a : anon lit actualites';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7a anon ne lit pas actualites';
  end;

  set local role authenticated;
  begin
    perform count(*) from public.actualites;
    reset role;
    raise exception 'ECHEC 7b : authenticated lit actualites';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7b authenticated ne lit pas actualites';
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
    raise exception 'ECHEC 7f : authenticated supprime dans actualites';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 7f authenticated ne supprime pas';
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
-- 8. Catalogue : RLS, index, trigger, enums, privileges
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('8a RLS activee',
    (select relrowsecurity from pg_class
      where oid = 'public.actualites'::regclass));
  perform pg_temp.verifie('8b aucune policy',
    (select count(*) = 0 from pg_policies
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
  perform pg_temp.verifie('8f aucun droit pour anon et authenticated',
    not has_table_privilege('anon', 'public.actualites', 'select,insert,update,delete')
    and not has_table_privilege('authenticated', 'public.actualites', 'select,insert,update,delete'));
end;
$$;

rollback;