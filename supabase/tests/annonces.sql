-- Test de la migration 10 : annonces
-- Execution : Get-Content supabase\tests\annonces.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Attendu : 54 controles distincts (1a a 7h), aucune ligne ECHEC / ERROR, puis ROLLBACK.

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
-- 1. Fonction pure annonce_lien_valide
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('1a lien vide (null) accepte',
    public.annonce_lien_valide(null) is true);
  perform pg_temp.verifie('1b https accepte',
    public.annonce_lien_valide('https://example.com') is true);
  perform pg_temp.verifie('1c schema en majuscules accepte',
    public.annonce_lien_valide('HTTP://Example.com/a?b=1') is true);
  perform pg_temp.verifie('1d chemin interne "/" accepte',
    public.annonce_lien_valide('/') is true);
  perform pg_temp.verifie('1e chemin interne /petition accepte',
    public.annonce_lien_valide('/petition') is true);
  perform pg_temp.verifie('1f chemin avec requete et ancre accepte',
    public.annonce_lien_valide('/a/b?x=1#y') is true);
  perform pg_temp.verifie('1g lien // refuse',
    public.annonce_lien_valide('//evil.com') is false);
  perform pg_temp.verifie('1h javascript: refuse',
    public.annonce_lien_valide('javascript:alert(1)') is false);
  perform pg_temp.verifie('1i data: refuse',
    public.annonce_lien_valide('data:text/html,x') is false);
  perform pg_temp.verifie('1j https:// sans hote refuse',
    public.annonce_lien_valide('https://') is false);
  perform pg_temp.verifie('1k espace dans une url refuse',
    public.annonce_lien_valide('https://a b.com') is false);
  perform pg_temp.verifie('1l espace dans un chemin refuse',
    public.annonce_lien_valide('/a b') is false);
  perform pg_temp.verifie('1m antislash refuse',
    public.annonce_lien_valide('https://a\b') is false);
  perform pg_temp.verifie('1n chaine vide refusee',
    public.annonce_lien_valide('') is false);
  perform pg_temp.verifie('1o chemin sans slash refuse',
    public.annonce_lien_valide('petition') is false);
  perform pg_temp.verifie('1p lien de 500 caracteres accepte',
    public.annonce_lien_valide('https://' || repeat('a', 492)) is true);
  perform pg_temp.verifie('1q lien de 501 caracteres refuse',
    public.annonce_lien_valide('https://' || repeat('a', 493)) is false);
  perform pg_temp.verifie('1r ftp refuse',
    public.annonce_lien_valide('ftp://x.com') is false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Insertion : valeurs par defaut, ordre non unique
-- ---------------------------------------------------------------------------
insert into public.annonces (id, texte, auteur_id)
values ('00000000-0000-0000-0000-0000000000a1', 'Annonce A',
        '00000000-0000-0000-0000-0000000000f1');

insert into public.annonces (id, texte, lien, ordre, active)
values ('00000000-0000-0000-0000-0000000000a2', 'Annonce B', '/petition', 5, false);

insert into public.annonces (id, texte, ordre)
values ('00000000-0000-0000-0000-0000000000a3', 'Annonce C', 1),
       ('00000000-0000-0000-0000-0000000000a4', 'Annonce D', 1);

do $$
begin
  perform pg_temp.verifie('2a valeurs par defaut (ordre 0, active, sans lien)',
    (select ordre = 0 and active is true and lien is null
            and created_at is not null and updated_at is not null
       from public.annonces
      where id = '00000000-0000-0000-0000-0000000000a1'));
  perform pg_temp.verifie('2b valeurs saisies conservees',
    (select lien = '/petition' and ordre = 5 and active is false
       from public.annonces
      where id = '00000000-0000-0000-0000-0000000000a2'));
  perform pg_temp.verifie('2c ordre non unique : deux annonces au meme ordre',
    (select count(*) = 2 from public.annonces
      where ordre = 1
        and id in ('00000000-0000-0000-0000-0000000000a3',
                   '00000000-0000-0000-0000-0000000000a4')));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Contraintes
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.exige_erreur('3a texte vide',
    $q$insert into public.annonces (texte) values ('')$q$, '23514');
  perform pg_temp.exige_erreur('3b texte blanc',
    $q$insert into public.annonces (texte) values ('   ')$q$, '23514');
  perform pg_temp.exige_erreur('3c texte de 301 caracteres',
    format($q$insert into public.annonces (texte) values (%L)$q$, repeat('t', 301)), '23514');

  insert into public.annonces (id, texte)
  values ('00000000-0000-0000-0000-0000000000a5', repeat('t', 300));
  perform pg_temp.verifie('3d texte de 300 caracteres accepte',
    (select length(texte) = 300 from public.annonces
      where id = '00000000-0000-0000-0000-0000000000a5'));

  perform pg_temp.exige_erreur('3e ordre negatif',
    $q$insert into public.annonces (texte, ordre) values ('T', -1)$q$, '23514');
  perform pg_temp.exige_erreur('3f lien javascript:',
    $q$insert into public.annonces (texte, lien) values ('T', 'javascript:alert(1)')$q$, '23514');
  perform pg_temp.exige_erreur('3g lien vide (chaine vide)',
    $q$insert into public.annonces (texte, lien) values ('T', '')$q$, '23514');
  perform pg_temp.exige_erreur('3h lien de 501 caracteres',
    format($q$insert into public.annonces (texte, lien) values ('T', %L)$q$,
           'https://' || repeat('a', 493)), '23514');
  perform pg_temp.exige_erreur('3i texte absent',
    $q$insert into public.annonces (texte) values (null)$q$, '23502');
  perform pg_temp.exige_erreur('3j ordre hors limites (smallint)',
    $q$insert into public.annonces (texte, ordre) values ('T', 40000)$q$, '22003');
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Immuabilite et modifications autorisees
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.exige_erreur('4a id immuable',
    $q$update public.annonces set id = gen_random_uuid()
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4b created_at immuable',
    $q$update public.annonces set created_at = '2000-01-01'
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4c auteur_id immuable',
    $q$update public.annonces set auteur_id = gen_random_uuid()
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, 'P0001');
  perform pg_temp.exige_erreur('4d lien invalide refuse a la modification',
    $q$update public.annonces set lien = 'javascript:x'
       where id = '00000000-0000-0000-0000-0000000000a1'$q$, '23514');
end;
$$;

update public.annonces
   set texte = 'Annonce A modifiee', lien = 'https://cnai-benin.org', ordre = 3, active = false
 where id = '00000000-0000-0000-0000-0000000000a1';

do $$
begin
  perform pg_temp.verifie('4e texte, lien, ordre et etat modifiables',
    (select texte = 'Annonce A modifiee' and lien = 'https://cnai-benin.org'
            and ordre = 3 and active is false
       from public.annonces
      where id = '00000000-0000-0000-0000-0000000000a1'));
end;
$$;

update public.annonces set lien = null
 where id = '00000000-0000-0000-0000-0000000000a1';

do $$
begin
  perform pg_temp.verifie('4f lien supprimable (remis a null)',
    (select lien is null from public.annonces
      where id = '00000000-0000-0000-0000-0000000000a1'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Suppression autorisee pour le proprietaire de la base
-- ---------------------------------------------------------------------------
delete from public.annonces where id = '00000000-0000-0000-0000-0000000000a3';

do $$
begin
  perform pg_temp.verifie('5a suppression possible',
    not exists (select 1 from public.annonces
                 where id = '00000000-0000-0000-0000-0000000000a3'));
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Table et fonctions fermees a l'API
-- ---------------------------------------------------------------------------
do $$
begin
  set local role anon;
  begin
    perform count(*) from public.annonces;
    reset role;
    raise notice 'OK 6a anon lit les colonnes publiques (lecture ouverte)';
  exception when insufficient_privilege then
    reset role;
    raise exception 'ECHEC 6a : anon devrait lire les colonnes publiques';
  end;

  set local role authenticated;
  begin
    perform count(*) from public.annonces;
    reset role;
    raise notice 'OK 6b authenticated lit annonces (lecture ouverte, filtree par RLS)';
  exception when insufficient_privilege then
    reset role;
    raise exception 'ECHEC 6b : authenticated devrait lire annonces';
  end;

  set local role anon;
  begin
    insert into public.annonces (texte) values ('Intrus');
    reset role;
    raise exception 'ECHEC 6c : anon insere dans annonces';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 6c anon n''insere pas';
  end;

  set local role authenticated;
  begin
    insert into public.annonces (texte) values ('Intrus');
    reset role;
    raise exception 'ECHEC 6d : authenticated insere dans annonces';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 6d authenticated n''insere pas';
  end;

  set local role anon;
  begin
    update public.annonces set texte = 'Pirate';
    reset role;
    raise exception 'ECHEC 6e : anon modifie annonces';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 6e anon ne modifie pas';
  end;

  set local role authenticated;
  begin
    delete from public.annonces;
    reset role;
    raise notice 'OK 6f authenticated sans droit admin : suppression filtree par RLS';
  exception when insufficient_privilege then
    reset role;
    raise exception 'ECHEC 6f : authenticated sans droit de suppression';
  end;

  set local role anon;
  begin
    perform public.annonce_lien_valide(null);
    reset role;
    raise exception 'ECHEC 6g : anon execute annonce_lien_valide';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 6g anon n''execute pas annonce_lien_valide';
  end;

  set local role authenticated;
  begin
    perform public.annonces_00_garde();
    reset role;
    raise exception 'ECHEC 6h : authenticated execute annonces_00_garde';
  exception when insufficient_privilege then
    reset role;
    raise notice 'OK 6h authenticated n''execute pas annonces_00_garde';
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Catalogue : RLS, index, triggers, contrainte, privileges
-- ---------------------------------------------------------------------------
do $$
begin
  perform pg_temp.verifie('7a RLS activee',
    (select relrowsecurity from pg_class
      where oid = 'public.annonces'::regclass));
  perform pg_temp.verifie('7b cinq policies',
    (select count(*) = 5 from pg_policies
      where schemaname = 'public' and tablename = 'annonces'));
  perform pg_temp.verifie('7c index des annonces actives present',
    exists (select 1 from pg_indexes
             where schemaname = 'public' and indexname = 'annonces_actives_idx'));
  perform pg_temp.verifie('7d index partiel (filtre sur active)',
    (select indpred is not null from pg_index
      where indexrelid = 'public.annonces_actives_idx'::regclass));
  perform pg_temp.verifie('7e trigger de garde present',
    exists (select 1 from pg_trigger
             where tgrelid = 'public.annonces'::regclass
               and tgname = 'annonces_00_garde' and not tgisinternal));
  perform pg_temp.verifie('7f trigger updated_at present',
    exists (select 1 from pg_trigger
             where tgrelid = 'public.annonces'::regclass
               and tgname = 'trg_annonces_updated_at' and not tgisinternal));
  perform pg_temp.verifie('7g contrainte du lien presente',
    exists (select 1 from pg_constraint
             where conrelid = 'public.annonces'::regclass
               and conname = 'annonces_lien_valide'));
  perform pg_temp.verifie('7h droits : anon lit par colonnes sans auteur_id, authenticated complet',
    not has_table_privilege('anon', 'public.annonces', 'select,insert,update,delete') and has_column_privilege('anon', 'public.annonces', 'texte', 'select') and not has_column_privilege('anon', 'public.annonces', 'auteur_id', 'select')
    and has_table_privilege('authenticated', 'public.annonces', 'select') and has_table_privilege('authenticated', 'public.annonces', 'insert') and has_table_privilege('authenticated', 'public.annonces', 'update') and has_table_privilege('authenticated', 'public.annonces', 'delete'));
end;
$$;

rollback;