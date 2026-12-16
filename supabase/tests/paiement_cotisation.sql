-- Test de la migration 28 : creer_paiement_cotisation, et son lien avec
-- creer_paiement_inscription (un seul paiement en attente par membre).
-- Style des tests de paiement : tout est annule a la fin (ROLLBACK).
-- pg_temp.appelle joue le role demande et renvoie le texte retourne par la fonction,
-- ou ERR:<SQLSTATE>. pg_temp.refus_cot renvoie <SQLSTATE>:<message> : plusieurs refus
-- partagent le code 23514, on les distingue par leur message.
-- Les membres sont prepares par le proprietaire de la base (les gardes de statut ne
-- s'appliquent qu'aux roles API).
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
create function pg_temp.creer_cot(p uuid, n integer)
returns text language sql as $$
  select pg_temp.appelle('service_role',
    format('select public.creer_paiement_cotisation(%L::uuid, %L::integer)', p, n));
$$;

create function pg_temp.creer_ins(p uuid)
returns text language sql as $$
  select pg_temp.appelle('service_role',
    format('select public.creer_paiement_inscription(%L::uuid)', p));
$$;

create function pg_temp.confirmer(ref text, montant integer, devise text)
returns text language sql as $$
  select pg_temp.appelle('service_role',
    format('select public.confirmer_paiement(%L, %L::integer, %L)', ref, montant, devise));
$$;

-- Refus attendu : renvoie <SQLSTATE>:<message> (aucun paiement n'est cree en cas de refus).
create function pg_temp.refus_cot(p uuid, n integer)
returns text language sql as $$
  select e.etat || ':' || coalesce(e.msg, '')
  from pg_temp.essai(null, 'service_role',
         format('select public.creer_paiement_cotisation(%L::uuid, %L::integer)', p, n)) as e;
$$;

do $$
declare
  u1 constant uuid := '00000000-0000-0000-0000-0000000000d1';
  u2 constant uuid := '00000000-0000-0000-0000-0000000000d2';
  u3 constant uuid := '00000000-0000-0000-0000-0000000000d3';
  u4 constant uuid := '00000000-0000-0000-0000-0000000000d4';
  u5 constant uuid := '00000000-0000-0000-0000-0000000000d5';
  u6 constant uuid := '00000000-0000-0000-0000-0000000000d6';
  u7 constant uuid := '00000000-0000-0000-0000-0000000000d7';
  d_atl smallint;
  c_atl smallint;
  m0 date;
  r1 text;
  r2 text;
  r3 text;
  r4 text;
  r5 text;
  r6 text;
  r7 text;
  r8 text;
  r9 text;
begin
  -- Jeu de donnees : u1 (cycle complet), u2 en attente, u3 rejete, u4 suspendu,
  -- u5 et u6 (autre paiement en attente), u7 (mode reel).
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (u1, 'authenticated', 'authenticated', 'd1@test.local'),
    (u2, 'authenticated', 'authenticated', 'd2@test.local'),
    (u3, 'authenticated', 'authenticated', 'd3@test.local'),
    (u4, 'authenticated', 'authenticated', 'd4@test.local'),
    (u5, 'authenticated', 'authenticated', 'd5@test.local'),
    (u6, 'authenticated', 'authenticated', 'd6@test.local'),
    (u7, 'authenticated', 'authenticated', 'd7@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (u1, 'Test', 'D1', 'd1@test.local', '0100000041', d_atl, c_atl),
    (u2, 'Test', 'D2', 'd2@test.local', '0100000042', d_atl, c_atl),
    (u3, 'Test', 'D3', 'd3@test.local', '0100000043', d_atl, c_atl),
    (u4, 'Test', 'D4', 'd4@test.local', '0100000044', d_atl, c_atl),
    (u5, 'Test', 'D5', 'd5@test.local', '0100000045', d_atl, c_atl),
    (u6, 'Test', 'D6', 'd6@test.local', '0100000046', d_atl, c_atl),
    (u7, 'Test', 'D7', 'd7@test.local', '0100000047', d_atl, c_atl);

  update public.profils set statut = 'valide' where id in (u1, u4, u5, u6, u7);
  update public.profils set statut = 'suspendu' where id = u4;
  update public.profils set statut = 'rejete', motif_rejet = 'Test' where id = u3;

  -- Mois courant, calcule comme la fonction (fuseau du Benin)
  m0 := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;

  -- ===== 1 : DROITS =====
  perform pg_temp.verifie('1a anon : creation refusee',
    pg_temp.appelle('anon', format('select public.creer_paiement_cotisation(%L::uuid, 1)', u1)) = 'ERR:42501');
  perform pg_temp.verifie('1b authenticated : creation refusee',
    pg_temp.appelle('authenticated', format('select public.creer_paiement_cotisation(%L::uuid, 1)', u1)) = 'ERR:42501');

  -- ===== 2 : CREATION =====
  r1 := pg_temp.creer_cot(u1, 3);
  perform pg_temp.verifie('2a creation : une reference SIM- est renvoyee', r1 like 'SIM-%');
  perform pg_temp.verifie('2b le paiement est en attente, cotisation, 1500, nb_mois 3, bon membre, simulation',
    (select count(*) from public.paiements
      where reference_fedapay = r1 and profil_id = u1 and statut = 'en_attente'
        and type = 'cotisation' and montant_fcfa = 1500 and nb_mois = 3 and mode_simulation) = 1);

  -- ===== 3 : IDEMPOTENCE (meme nombre de mois) =====
  r2 := pg_temp.creer_cot(u1, 3);
  perform pg_temp.verifie('3a second appel : meme reference', r2 = r1);
  perform pg_temp.verifie('3b un seul paiement en attente pour le membre',
    (select count(*) from public.paiements where profil_id = u1 and statut = 'en_attente') = 1);

  -- ===== 4 : REMPLACEMENT (autre nombre de mois, paiement recent) =====
  r3 := pg_temp.creer_cot(u1, 2);
  perform pg_temp.verifie('4a remplacement : une nouvelle reference est creee',
    r3 like 'SIM-%' and r3 <> r1);
  perform pg_temp.verifie('4b le nouveau paiement : cotisation, 1000, nb_mois 2, en attente',
    (select count(*) from public.paiements
      where reference_fedapay = r3 and profil_id = u1 and type = 'cotisation'
        and montant_fcfa = 1000 and nb_mois = 2 and statut = 'en_attente') = 1);
  perform pg_temp.verifie('4c l''ancien paiement est passe a echoue',
    (select statut from public.paiements where reference_fedapay = r1) = 'echoue');
  perform pg_temp.verifie('4d le journal contient paiement_expire avec le motif remplace',
    (select count(*) from public.journal_admin
      where action = 'paiement_expire' and acteur_id is null and cible_profil_id = u1
        and details ->> 'reference' = r1
        and details ->> 'motif' = 'remplace'
        and (details ->> 'montant_fcfa')::integer = 1500
        and details ->> 'paiement_id' =
          (select id::text from public.paiements where reference_fedapay = r1)) = 1);
  perform pg_temp.verifie('4e le seul paiement en attente est le nouveau',
    (select reference_fedapay from public.paiements
      where profil_id = u1 and statut = 'en_attente') = r3);

  -- ===== 5 : EXPIRATION (delai ramene a 0 : created_at est immuable) =====
  update public.parametres set valeur = '0'::jsonb where cle = 'delai_paiement_attente_minutes';
  r4 := pg_temp.creer_cot(u1, 2);
  update public.parametres set valeur = '30'::jsonb where cle = 'delai_paiement_attente_minutes';
  perform pg_temp.verifie('5a expiration : une nouvelle reference est creee',
    r4 like 'SIM-%' and r4 <> r3);
  perform pg_temp.verifie('5b l''ancien paiement est passe a echoue',
    (select statut from public.paiements where reference_fedapay = r3) = 'echoue');
  perform pg_temp.verifie('5c le journal contient paiement_expire avec le motif expire',
    (select count(*) from public.journal_admin
      where action = 'paiement_expire' and acteur_id is null and cible_profil_id = u1
        and details ->> 'reference' = r3
        and details ->> 'motif' = 'expire') = 1);
  perform pg_temp.verifie('5d le seul paiement en attente est le nouveau',
    (select reference_fedapay from public.paiements
      where profil_id = u1 and statut = 'en_attente') = r4);

  -- ===== 6 : CONFIRMATION ET MOIS COUVERTS =====
  perform pg_temp.verifie('6a confirmation de 2 mois : retour confirme',
    pg_temp.confirmer(r4, 1000, 'XOF') = 'confirme');
  perform pg_temp.verifie('6b les mois couverts sont le mois courant et le suivant',
    (select array_agg(mois order by mois) from public.cotisations where profil_id = u1)
      = array[m0, (m0 + interval '1 month')::date]);
  perform pg_temp.verifie('6c une quittance COT valide est emise',
    (select count(*) from public.quittances q
       join public.paiements p on p.id = q.paiement_id
      where p.reference_fedapay = r4 and q.type = 'cotisation'
        and q.numero like 'QT-%-COT-%'
        and public.quittance_numero_valide(q.numero)) = 1);

  -- ===== 7 : SUITE DES MOIS (le premier mois suit le dernier mois couvert) =====
  r5 := pg_temp.creer_cot(u1, 10);
  perform pg_temp.verifie('7a confirmation de 10 mois : retour confirme',
    pg_temp.confirmer(r5, 5000, 'XOF') = 'confirme');
  perform pg_temp.verifie('7b douze mois couverts, le dernier est le mois courant + 11',
    (select count(*) from public.cotisations where profil_id = u1) = 12
    and (select max(mois) from public.cotisations where profil_id = u1)
      = (m0 + interval '11 months')::date);

  -- ===== 8 : PLAFOND (mois courant + 12) =====
  r6 := pg_temp.creer_cot(u1, 1);
  perform pg_temp.verifie('8a un mois de plus atteint le plafond : accepte', r6 like 'SIM-%');
  perform pg_temp.verifie('8b deux mois de plus depassent le plafond : 23514',
    pg_temp.refus_cot(u1, 2) like '23514:Les mois demandes%');
  perform pg_temp.verifie('8c le refus ne touche pas le paiement en attente',
    (select statut from public.paiements where reference_fedapay = r6) = 'en_attente');
  perform pg_temp.verifie('8d confirmation d''un montant faux : 23514',
    pg_temp.confirmer(r6, 1000, 'XOF') = 'ERR:23514');
  perform pg_temp.verifie('8e aucun mois enregistre par la confirmation refusee',
    (select count(*) from public.cotisations where profil_id = u1) = 12);

  -- ===== 9 : NOMBRE DE MOIS INVALIDE =====
  perform pg_temp.verifie('9a zero mois : 22023', pg_temp.creer_cot(u1, 0) = 'ERR:22023');
  perform pg_temp.verifie('9b nombre negatif : 22023', pg_temp.creer_cot(u1, -1) = 'ERR:22023');
  perform pg_temp.verifie('9c nombre nul : 22023', pg_temp.creer_cot(u1, null) = 'ERR:22023');

  -- ===== 10 : TROP DE MOIS (plus que mois_avance_max) =====
  perform pg_temp.verifie('10a treize mois : 23514, trop de mois',
    pg_temp.refus_cot(u1, 13) like '23514:Trop de mois%');

  -- ===== 11 : MEMBRE INCONNU OU NUL =====
  perform pg_temp.verifie('11a membre inconnu : P0002',
    pg_temp.creer_cot('00000000-0000-0000-0000-0000000000ff', 1) = 'ERR:P0002');
  perform pg_temp.verifie('11b membre nul : P0002', pg_temp.creer_cot(null, 1) = 'ERR:P0002');

  -- ===== 12 : STATUT DU MEMBRE =====
  perform pg_temp.verifie('12a membre en attente : 23514',
    pg_temp.refus_cot(u2, 1) like '23514:Ce membre ne peut pas payer%');
  perform pg_temp.verifie('12b membre rejete : 23514',
    pg_temp.refus_cot(u3, 1) like '23514:Ce membre ne peut pas payer%');
  r7 := pg_temp.creer_cot(u4, 3);
  perform pg_temp.verifie('12c membre suspendu : creation acceptee', r7 like 'SIM-%');
  perform pg_temp.verifie('12d le paiement du suspendu : cotisation, 1500, nb_mois 3, en attente',
    (select count(*) from public.paiements
      where reference_fedapay = r7 and profil_id = u4 and type = 'cotisation'
        and montant_fcfa = 1500 and nb_mois = 3 and statut = 'en_attente') = 1);

  -- ===== 13 : PAIEMENT D'UN AUTRE TYPE EN ATTENTE =====
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('renouvellement', 2000, u5, 'SIM-TEST-REN2');
  perform pg_temp.verifie('13a renouvellement en attente : cotisation refusee 23514',
    pg_temp.refus_cot(u5, 1) like '23514:Un autre paiement est deja en attente%');
  r8 := pg_temp.creer_ins(u6);
  perform pg_temp.verifie('13b inscription en attente : cotisation refusee 23514',
    pg_temp.refus_cot(u6, 1) like '23514:Un autre paiement est deja en attente%');
  perform pg_temp.verifie('13c l''inscription en attente n''est pas touchee',
    (select statut from public.paiements where reference_fedapay = r8) = 'en_attente');
  perform pg_temp.verifie('13d cotisation en attente : creation d''inscription refusee 23514',
    pg_temp.creer_ins(u1) = 'ERR:23514'
    and (select statut from public.paiements where reference_fedapay = r6) = 'en_attente');

  -- ===== 14 : PARAMETRES INVALIDES =====
  update public.parametres set valeur = '0'::jsonb where cle = 'cotisation_mensuelle_fcfa';
  perform pg_temp.verifie('14a cotisation mensuelle a 0 : creation refusee 55000',
    pg_temp.creer_cot(u1, 1) = 'ERR:55000');
  update public.parametres set valeur = '500'::jsonb where cle = 'cotisation_mensuelle_fcfa';
  update public.parametres set valeur = '0'::jsonb where cle = 'mois_avance_max';
  perform pg_temp.verifie('14b mois d''avance a 0 : creation refusee 55000',
    pg_temp.creer_cot(u1, 1) = 'ERR:55000');
  update public.parametres set valeur = '12'::jsonb where cle = 'mois_avance_max';

  -- ===== 15 : MODE REEL =====
  update public.parametres set valeur = 'false'::jsonb where cle = 'paiement_mode_simulation';
  r9 := pg_temp.creer_cot(u7, 1);
  update public.parametres set valeur = 'true'::jsonb where cle = 'paiement_mode_simulation';
  perform pg_temp.verifie('15a mode reel : reference CNAI-', r9 like 'CNAI-%');
  perform pg_temp.verifie('15b mode reel : mode_simulation faux sur le paiement',
    (select mode_simulation = false from public.paiements where reference_fedapay = r9));
end;
$$;

rollback;
