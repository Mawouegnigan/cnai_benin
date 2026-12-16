-- Test de la migration 20 : fonctions de paiement (creer_paiement_inscription,
-- confirmer_paiement). Style des tests RLS : tout est annule a la fin (ROLLBACK).
-- Les appels passent par pg_temp.appelle : elle joue le role demande et renvoie le
-- texte retourne par la fonction, ou ERR:<SQLSTATE> en cas d'erreur.
begin;

create function pg_temp.verifie(nom text, cond boolean)
returns void language plpgsql as $$
begin
  if cond is true then
    raise notice 'OK %', nom;
  else
    raise exception 'ECHEC %', nom;
  end if;
end $$;

create function pg_temp.essai(uid uuid, r text, q text, out etat text, out n bigint, out msg text)
language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when uid is null then ''
         else json_build_object('sub', uid, 'role', r)::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), true);
  execute format('set local role %I', r);
  begin
    execute q;
    get diagnostics n = row_count;
    etat := 'OK';
  exception when others then
    etat := sqlstate;
    msg := sqlerrm;
    n := -1;
  end;
  reset role;
end $$;

create function pg_temp.appelle(r text, q text)
returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  execute format('set local role %I', r);
  begin
    execute q into v;
  exception when others then
    v := 'ERR:' || sqlstate;
  end;
  reset role;
  return v;
end $$;

-- Appels comme le fera le serveur : role service_role.
create function pg_temp.creer(p uuid)
returns text language sql as $$
  select pg_temp.appelle('service_role',
    format('select public.creer_paiement_inscription(%L::uuid)', p));
$$;

create function pg_temp.confirmer(ref text, montant integer, devise text)
returns text language sql as $$
  select pg_temp.appelle('service_role',
    format('select public.confirmer_paiement(%L, %L::integer, %L)', ref, montant, devise));
$$;

do $$
declare
  u1 constant uuid := '00000000-0000-0000-0000-0000000000f1';
  u2 constant uuid := '00000000-0000-0000-0000-0000000000f2';
  d_atl smallint;
  c_atl smallint;
  r1 text;
  r2 text;
  r3 text;
  r4 text;
begin
  -- Jeu de donnees : deux membres (u1 pour le cycle normal, u2 pour les cas limites).
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (u1, 'authenticated', 'authenticated', 'f1@test.local'),
    (u2, 'authenticated', 'authenticated', 'f2@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (u1, 'Test', 'F1', 'f1@test.local', '0100000021', d_atl, c_atl),
    (u2, 'Test', 'F2', 'f2@test.local', '0100000022', d_atl, c_atl);

  -- ===== 1 : DROITS =====
  perform pg_temp.verifie('1a anon : creation refusee',
    pg_temp.appelle('anon', format('select public.creer_paiement_inscription(%L::uuid)', u1)) = 'ERR:42501');
  perform pg_temp.verifie('1b authenticated : creation refusee',
    pg_temp.appelle('authenticated', format('select public.creer_paiement_inscription(%L::uuid)', u1)) = 'ERR:42501');
  perform pg_temp.verifie('1c anon : confirmation refusee',
    pg_temp.appelle('anon', $q$select public.confirmer_paiement('SIM-X', 2000, 'XOF')$q$) = 'ERR:42501');
  perform pg_temp.verifie('1d authenticated : confirmation refusee',
    pg_temp.appelle('authenticated', $q$select public.confirmer_paiement('SIM-X', 2000, 'XOF')$q$) = 'ERR:42501');
  perform pg_temp.verifie('1e service_role : lecture directe de paiements refusee',
    (pg_temp.essai(null, 'service_role', 'select 1 from public.paiements')).etat = '42501');
  perform pg_temp.verifie('1f service_role : insertion directe dans paiements refusee',
    (pg_temp.essai(null, 'service_role',
      format('insert into public.paiements (type, montant_fcfa, profil_id) values (%L, 2000, %L)', 'inscription', u1))).etat = '42501');
  perform pg_temp.verifie('1g service_role : lecture directe de compteurs_quittance refusee',
    (pg_temp.essai(null, 'service_role', 'select 1 from public.compteurs_quittance')).etat = '42501');
  perform pg_temp.verifie('1h service_role : insertion directe dans compteurs_quittance refusee',
    (pg_temp.essai(null, 'service_role', 'insert into public.compteurs_quittance (annee) values (2099)')).etat = '42501');

  -- ===== 2 : CREATION =====
  r1 := pg_temp.creer(u1);
  perform pg_temp.verifie('2a creation : une reference SIM- est renvoyee', r1 like 'SIM-%');
  perform pg_temp.verifie('2b le paiement est en attente, inscription, 2500, nb_mois 1, bon membre, simulation',
    (select count(*) from public.paiements
      where reference_fedapay = r1 and profil_id = u1 and statut = 'en_attente'
        and type = 'inscription' and montant_fcfa = 2500 and nb_mois = 1 and mode_simulation) = 1);

  -- ===== 3 : IDEMPOTENCE =====
  r2 := pg_temp.creer(u1);
  perform pg_temp.verifie('3a second appel : meme reference', r2 = r1);
  perform pg_temp.verifie('3b un seul paiement en attente pour le membre',
    (select count(*) from public.paiements where profil_id = u1 and statut = 'en_attente') = 1);

  -- ===== 4 : MEMBRE INCONNU OU NUL =====
  perform pg_temp.verifie('4a membre inconnu : P0002',
    pg_temp.creer('00000000-0000-0000-0000-0000000000ff') = 'ERR:P0002');
  perform pg_temp.verifie('4b membre nul : P0002', pg_temp.creer(null) = 'ERR:P0002');

  -- ===== 5 : CONFIRMATION REFUSEE =====
  perform pg_temp.verifie('5a reference inconnue : P0002',
    pg_temp.confirmer('SIM-INCONNU', 2000, 'XOF') = 'ERR:P0002');
  perform pg_temp.verifie('5b reference nulle : P0002',
    pg_temp.confirmer(null, 2000, 'XOF') = 'ERR:P0002');
  perform pg_temp.verifie('5c montant faux : 23514', pg_temp.confirmer(r1, 1500, 'XOF') = 'ERR:23514');
  perform pg_temp.verifie('5d devise fausse : 23514', pg_temp.confirmer(r1, 2500, 'EUR') = 'ERR:23514');
  perform pg_temp.verifie('5e le paiement reste en attente, sans quittance',
    (select statut from public.paiements where reference_fedapay = r1) = 'en_attente'
    and not exists (
      select 1 from public.quittances q
      join public.paiements p on p.id = q.paiement_id
      where p.reference_fedapay = r1));

  -- ===== 6 : EXPIRATION (delai ramene a 0 : created_at est immuable) =====
  update public.parametres set valeur = '0'::jsonb where cle = 'delai_paiement_attente_minutes';
  r3 := pg_temp.creer(u1);
  update public.parametres set valeur = '30'::jsonb where cle = 'delai_paiement_attente_minutes';
  perform pg_temp.verifie('6a expiration : une nouvelle reference est creee',
    r3 like 'SIM-%' and r3 <> r1);
  perform pg_temp.verifie('6b l''ancien paiement est passe a echoue',
    (select statut from public.paiements where reference_fedapay = r1) = 'echoue');
  perform pg_temp.verifie('6c le seul paiement en attente est le nouveau',
    (select reference_fedapay from public.paiements
      where profil_id = u1 and statut = 'en_attente') = r3);
  perform pg_temp.verifie('6d le journal contient paiement_expire',
    (select count(*) from public.journal_admin
      where action = 'paiement_expire' and acteur_id is null and cible_profil_id = u1
        and details ->> 'reference' = r1
        and (details ->> 'montant_fcfa')::integer = 2500
        and details ->> 'paiement_id' =
          (select id::text from public.paiements where reference_fedapay = r1)) = 1);

  -- ===== 7 : CONFIRMATION NORMALE =====
  perform pg_temp.verifie('7a confirmation : retour confirme',
    pg_temp.confirmer(r3, 2500, 'XOF') = 'confirme');
  perform pg_temp.verifie('7b statut confirme et date de confirmation posee',
    (select statut = 'confirme' and confirme_le is not null
       from public.paiements where reference_fedapay = r3));
  perform pg_temp.verifie('7c une quittance INS est emise',
    (select count(*) from public.quittances q
       join public.paiements p on p.id = q.paiement_id
      where p.reference_fedapay = r3 and q.type = 'inscription'
        and q.numero like 'QT-%-INS-%') = 1);
  perform pg_temp.verifie('7d le journal contient paiement_confirme',
    (select count(*) from public.journal_admin
      where action = 'paiement_confirme' and acteur_id is null and cible_profil_id = u1
        and details ->> 'reference' = r3
        and (details ->> 'montant_fcfa')::integer = 2500) = 1);

  -- ===== 8 : REJEU =====
  perform pg_temp.verifie('8a rejeu : retour deja_confirme',
    pg_temp.confirmer(r3, 2500, 'XOF') = 'deja_confirme');
  perform pg_temp.verifie('8b rejeu : toujours une seule quittance',
    (select count(*) from public.quittances q
       join public.paiements p on p.id = q.paiement_id
      where p.reference_fedapay = r3) = 1);
  perform pg_temp.verifie('8c rejeu : toujours une seule ligne paiement_confirme',
    (select count(*) from public.journal_admin
      where action = 'paiement_confirme' and details ->> 'reference' = r3) = 1);
  perform pg_temp.verifie('8d rejeu avec un montant faux : 23514',
    pg_temp.confirmer(r3, 1500, 'XOF') = 'ERR:23514');

  -- ===== 9 : INSCRIPTION DEJA PAYEE =====
  perform pg_temp.verifie('9a inscription deja payee : creation refusee 23514',
    pg_temp.creer(u1) = 'ERR:23514');
  perform pg_temp.verifie('9b aucun paiement supplementaire cree',
    (select count(*) from public.paiements where profil_id = u1) = 2);

  -- ===== 10 : CONFIRMATION TARDIVE (paiement expire r1) =====
  perform pg_temp.verifie('10a confirmation d''un paiement echoue : confirmation_tardive',
    pg_temp.confirmer(r1, 2500, 'XOF') = 'confirmation_tardive');
  perform pg_temp.verifie('10b le paiement reste echoue, sans quittance',
    (select statut from public.paiements where reference_fedapay = r1) = 'echoue'
    and not exists (
      select 1 from public.quittances q
      join public.paiements p on p.id = q.paiement_id
      where p.reference_fedapay = r1));
  perform pg_temp.verifie('10c le journal contient une ligne paiement_confirmation_tardive',
    (select count(*) from public.journal_admin
      where action = 'paiement_confirmation_tardive' and acteur_id is null
        and cible_profil_id = u1 and details ->> 'reference' = r1) = 1);
  perform pg_temp.verifie('10d rejeu : meme retour, toujours une seule ligne de journal',
    pg_temp.confirmer(r1, 2500, 'XOF') = 'confirmation_tardive'
    and (select count(*) from public.journal_admin
          where action = 'paiement_confirmation_tardive'
            and details ->> 'reference' = r1) = 1);

  -- ===== 11 : PARAMETRES INVALIDES =====
  update public.parametres set valeur = '0'::jsonb where cle = 'montant_inscription_fcfa';
  perform pg_temp.verifie('11a montant a 0 : creation refusee 55000',
    pg_temp.creer(u2) = 'ERR:55000');
  update public.parametres set valeur = '2000'::jsonb where cle = 'montant_inscription_fcfa';
  perform pg_temp.verifie('11b aucun paiement cree pour u2',
    (select count(*) from public.paiements where profil_id = u2) = 0);

  -- ===== 12 : PAIEMENT D'UN AUTRE TYPE EN ATTENTE =====
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('renouvellement', 2000, u2, 'SIM-TEST-REN');
  perform pg_temp.verifie('12a renouvellement en attente : creation refusee 23514',
    pg_temp.creer(u2) = 'ERR:23514');
  update public.paiements set statut = 'annule' where reference_fedapay = 'SIM-TEST-REN';
  perform pg_temp.verifie('12b paiement annule : confirmation refusee 23514',
    pg_temp.confirmer('SIM-TEST-REN', 2000, 'XOF') = 'ERR:23514');

  -- ===== 13 : MODE REEL =====
  update public.parametres set valeur = 'false'::jsonb where cle = 'paiement_mode_simulation';
  r4 := pg_temp.creer(u2);
  update public.parametres set valeur = 'true'::jsonb where cle = 'paiement_mode_simulation';
  perform pg_temp.verifie('13a mode reel : reference CNAI-', r4 like 'CNAI-%');
  perform pg_temp.verifie('13b mode reel : mode_simulation faux sur le paiement',
    (select mode_simulation = false from public.paiements where reference_fedapay = r4));

  -- ===== 14 : DON SANS PROFIL =====
  insert into public.paiements (type, montant_fcfa, donateur_nom, reference_fedapay)
  values ('don', 500, 'Donateur Test', 'SIM-DON-1');
  perform pg_temp.verifie('14a don : retour confirme',
    pg_temp.confirmer('SIM-DON-1', 500, 'XOF') = 'confirme');
  perform pg_temp.verifie('14b don : quittance DON au nom du donateur',
    (select count(*) from public.quittances q
       join public.paiements p on p.id = q.paiement_id
      where p.reference_fedapay = 'SIM-DON-1' and q.type = 'don'
        and q.numero like 'QT-%-DON-%' and q.beneficiaire_nom = 'Donateur Test') = 1);
  perform pg_temp.verifie('14c don : journal sans cible',
    (select count(*) from public.journal_admin
      where action = 'paiement_confirme' and acteur_id is null and cible_profil_id is null
        and details ->> 'reference' = 'SIM-DON-1') = 1);
end;
$$;

rollback;