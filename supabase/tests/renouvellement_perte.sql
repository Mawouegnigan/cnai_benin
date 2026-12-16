-- Test de la migration 30 : perte de la qualite de membre actif (art. 59),
-- reactivation apres arrieres et renouvellement de la carte.
-- Tout est annule a la fin (ROLLBACK). Les dates sont relatives a aujourd'hui (heure du Benin).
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

-- Execute q avec le role r et renvoie son resultat, ou ERR:SQLSTATE.
create function pg_temp.appelle(uid uuid, r text, q text)
returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims',
    case when uid is null then ''
         else json_build_object('sub', uid, 'role', r)::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), true);
  execute format('set local role %I', r);
  begin
    execute q into v;
  exception when others then
    v := 'ERR:' || sqlstate;
  end;
  reset role;
  return v;
end $$;

-- Identifiant de test : 00000000-0000-0000-0000-0000000030xx
create function pg_temp.u(c text)
returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000030' || c)::uuid
$$;

create function pg_temp.statut(p uuid)
returns text language sql as $$
  select statut::text from public.profils where id = p
$$;

create function pg_temp.nb_journal(p uuid, a text)
returns bigint language sql as $$
  select count(*) from public.journal_admin where cible_profil_id = p and action::text = a
$$;

create function pg_temp.q_arr(p uuid)
returns text language sql as $$
  select format('select public.arrieres_bloquent_reactivation(%L)::text', p)
$$;

create function pg_temp.q_react(p uuid)
returns text language sql as $$
  select format('update public.profils set statut = ''valide'' where id = %L returning id::text', p)
$$;

-- Situation d'un membre lue par le serveur, sous la forme « impayes situation ».
create function pg_temp.sit(p uuid)
returns text language sql as $$
  select pg_temp.appelle(null, 'service_role', format(
    'select coalesce(mois_impayes::text, ''-'') || '' '' || situation::text from public.situation_cotisation_membre(%L)', p))
$$;

-- Ajoute un mois couvert, reculant de « recul » mois depuis le mois courant. Le trigger
-- d'enregistrement est desactive le temps de l'ajout (annule par le ROLLBACK).
create function pg_temp.couvre(profil uuid, recul integer, ref text)
returns void language plpgsql as $$
declare
  m0 date := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;
  pid uuid;
begin
  alter table public.paiements disable trigger paiements_zz_enregistrer_cotisations;
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
  values ('cotisation', 500, profil, ref, true, 1)
  returning id into pid;
  update public.paiements set statut = 'confirme' where id = pid;
  insert into public.cotisations (profil_id, mois, paiement_id)
  values (profil, (m0 - make_interval(months => recul))::date, pid);
  alter table public.paiements enable trigger paiements_zz_enregistrer_cotisations;
end $$;

-- Cree une carte dont l'echeance (date_fin, calculee par trigger) est fin_voulue.
create function pg_temp.carte(profil uuid, fin_voulue date)
returns void language plpgsql as $$
declare
  v_id uuid;
  v_fin date;
begin
  insert into public.adhesions (profil_id, type, date_debut, montant_fcfa)
  values (profil, 'renouvellement', (fin_voulue - interval '12 months')::date, 0)
  returning id, date_fin into v_id, v_fin;

  if v_fin is distinct from fin_voulue then
    update public.adhesions set date_debut = date_debut + (fin_voulue - v_fin)
    where id = v_id
    returning date_fin into v_fin;
  end if;

  if v_fin is distinct from fin_voulue then
    raise exception 'ECHEC carte : echeance % obtenue au lieu de %', v_fin, fin_voulue;
  end if;
end $$;

-- ---------------------------------------------------------------
-- Jeu de donnees
--   Constat et reactivation :
--     A = admin national (14 impayes), seul admin national au depart
--     C = admin departemental ATL (12 impayes)
--     D = membre, 11 impayes        E = membre, 12 impayes
--     F = membre sans cotisation    G = membre suspendu a la main (3 impayes)
--   Renouvellement (tous a jour sauf mention) :
--     11 = echeance dans 30 jours   12 = dans 31 jours   13 = depuis 10 jours
--     14 = echeance aujourd'hui     15 = 3 impayes       16 = sans cotisation
--     17 = sans carte               18 = suspendu        19 = en attente
-- ---------------------------------------------------------------
do $$
declare
  d_atl smallint; c_atl smallint; d_zou smallint; c_zou smallint; p_pres smallint;
  auj constant date := (now() at time zone 'Africa/Porto-Novo')::date;
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (pg_temp.u('a1'), 'authenticated', 'authenticated', 's30a@test.local'),
    (pg_temp.u('c1'), 'authenticated', 'authenticated', 's30c@test.local'),
    (pg_temp.u('d1'), 'authenticated', 'authenticated', 's30d@test.local'),
    (pg_temp.u('e1'), 'authenticated', 'authenticated', 's30e@test.local'),
    (pg_temp.u('f1'), 'authenticated', 'authenticated', 's30f@test.local'),
    (pg_temp.u('21'), 'authenticated', 'authenticated', 's30g@test.local'),
    (pg_temp.u('11'), 'authenticated', 'authenticated', 's30r1@test.local'),
    (pg_temp.u('12'), 'authenticated', 'authenticated', 's30r2@test.local'),
    (pg_temp.u('13'), 'authenticated', 'authenticated', 's30r3@test.local'),
    (pg_temp.u('14'), 'authenticated', 'authenticated', 's30r4@test.local'),
    (pg_temp.u('15'), 'authenticated', 'authenticated', 's30r5@test.local'),
    (pg_temp.u('16'), 'authenticated', 'authenticated', 's30r6@test.local'),
    (pg_temp.u('17'), 'authenticated', 'authenticated', 's30r7@test.local'),
    (pg_temp.u('18'), 'authenticated', 'authenticated', 's30r8@test.local'),
    (pg_temp.u('19'), 'authenticated', 'authenticated', 's30r9@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (pg_temp.u('a1'), 'Test', 'A', 's30a@test.local', '0100003001', d_zou, c_zou),
    (pg_temp.u('c1'), 'Test', 'C', 's30c@test.local', '0100003003', d_atl, c_atl),
    (pg_temp.u('d1'), 'Test', 'D', 's30d@test.local', '0100003004', d_atl, c_atl),
    (pg_temp.u('e1'), 'Test', 'E', 's30e@test.local', '0100003005', d_atl, c_atl),
    (pg_temp.u('f1'), 'Test', 'F', 's30f@test.local', '0100003006', d_atl, c_atl),
    (pg_temp.u('21'), 'Test', 'G', 's30g@test.local', '0100003007', d_atl, c_atl),
    (pg_temp.u('11'), 'Test', 'R1', 's30r1@test.local', '0100003011', d_atl, c_atl),
    (pg_temp.u('12'), 'Test', 'R2', 's30r2@test.local', '0100003012', d_atl, c_atl),
    (pg_temp.u('13'), 'Test', 'R3', 's30r3@test.local', '0100003013', d_atl, c_atl),
    (pg_temp.u('14'), 'Test', 'R4', 's30r4@test.local', '0100003014', d_atl, c_atl),
    (pg_temp.u('15'), 'Test', 'R5', 's30r5@test.local', '0100003015', d_atl, c_atl),
    (pg_temp.u('16'), 'Test', 'R6', 's30r6@test.local', '0100003016', d_atl, c_atl),
    (pg_temp.u('17'), 'Test', 'R7', 's30r7@test.local', '0100003017', d_atl, c_atl),
    (pg_temp.u('18'), 'Test', 'R8', 's30r8@test.local', '0100003018', d_atl, c_atl),
    (pg_temp.u('19'), 'Test', 'R9', 's30r9@test.local', '0100003019', d_atl, c_atl);

  -- Tous valides, sauf R9 qui reste en attente.
  update public.profils set statut = 'valide'
  where id::text like '00000000-0000-0000-0000-0000000030%' and id <> pg_temp.u('19');

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    (pg_temp.u('a1'), p_pres, 'national', null, current_date),
    (pg_temp.u('c1'), p_pres, 'departemental', d_atl, current_date);

  -- Reglages connus, annules par le ROLLBACK.
  update public.parametres set valeur = '12'::jsonb where cle = 'perte_membre_actif_mois';
  update public.parametres set valeur = '30'::jsonb where cle = 'delai_renouvellement_jours';

  -- Dernier mois couvert : impayes = recul - 1.
  perform pg_temp.couvre(pg_temp.u('a1'), 15, 'SIM-R30-A');
  perform pg_temp.couvre(pg_temp.u('c1'), 13, 'SIM-R30-C');
  perform pg_temp.couvre(pg_temp.u('d1'), 12, 'SIM-R30-D');
  perform pg_temp.couvre(pg_temp.u('e1'), 13, 'SIM-R30-E');
  perform pg_temp.couvre(pg_temp.u('21'), 4, 'SIM-R30-G');
  perform pg_temp.couvre(pg_temp.u('11'), 1, 'SIM-R30-R1');
  perform pg_temp.couvre(pg_temp.u('12'), 1, 'SIM-R30-R2');
  perform pg_temp.couvre(pg_temp.u('13'), 1, 'SIM-R30-R3');
  perform pg_temp.couvre(pg_temp.u('14'), 1, 'SIM-R30-R4');
  perform pg_temp.couvre(pg_temp.u('15'), 4, 'SIM-R30-R5');
  perform pg_temp.couvre(pg_temp.u('17'), 1, 'SIM-R30-R7');
  perform pg_temp.couvre(pg_temp.u('18'), 1, 'SIM-R30-R8');

  -- Cartes (echeance voulue).
  perform pg_temp.carte(pg_temp.u('11'), auj + 30);
  perform pg_temp.carte(pg_temp.u('12'), auj + 31);
  perform pg_temp.carte(pg_temp.u('13'), auj - 10);
  perform pg_temp.carte(pg_temp.u('14'), auj);
  perform pg_temp.carte(pg_temp.u('15'), auj - 10);
  perform pg_temp.carte(pg_temp.u('16'), auj - 10);
  perform pg_temp.carte(pg_temp.u('18'), auj - 10);

  -- Suspensions a la main (journal « suspension »).
  update public.profils set statut = 'suspendu' where id in (pg_temp.u('21'), pg_temp.u('18'));
end $$;

-- ===============================================================
-- 0 a 2 : MISE EN PLACE, CONSTAT ET REACTIVATION
-- ===============================================================
do $$
declare
  ua constant uuid := pg_temp.u('a1');
  uc constant uuid := pg_temp.u('c1');
  ud constant uuid := pg_temp.u('d1');
  ue constant uuid := pg_temp.u('e1');
  uf constant uuid := pg_temp.u('f1');
  ug constant uuid := pg_temp.u('21');
  q_constat constant text := 'select public.constater_pertes_membre_actif()::text';
begin
  -- ===== 0 : MISE EN PLACE =====
  perform pg_temp.verifie('0a roles synchronises depuis les mandats',
    (select role from public.profils where id = ua) = 'admin_national'
    and (select role from public.profils where id = uc) = 'admin_departement');
  perform pg_temp.verifie('0b douze mois couverts exactement',
    (select count(*) from public.cotisations
      where profil_id::text like '00000000-0000-0000-0000-0000000030%') = 12);
  perform pg_temp.verifie('0c sept cartes exactement',
    (select count(*) from public.adhesions
      where profil_id::text like '00000000-0000-0000-0000-0000000030%') = 7);
  perform pg_temp.verifie('0d situations de depart : 11 impayes pour D, 12 pour C et E',
    pg_temp.sit(ud) = '11 en_retard_prolonge'
    and pg_temp.sit(ue) = '12 en_retard_prolonge'
    and pg_temp.sit(uc) = '12 en_retard_prolonge');

  -- ===== 1 : CONSTAT DES PERTES DE QUALITE =====
  perform pg_temp.verifie('1a constat : C et E suspendus, deux au total',
    pg_temp.appelle(null, 'postgres', q_constat) = '2');
  perform pg_temp.verifie('1b E (12 impayes) et C (12 impayes) suspendus',
    pg_temp.statut(ue) = 'suspendu' and pg_temp.statut(uc) = 'suspendu');
  perform pg_temp.verifie('1c D (11 impayes) epargne', pg_temp.statut(ud) = 'valide');
  perform pg_temp.verifie('1d F (sans cotisation) epargne', pg_temp.statut(uf) = 'valide');
  perform pg_temp.verifie('1e A (dernier admin national actif) epargne', pg_temp.statut(ua) = 'valide');
  perform pg_temp.verifie('1f journal de E : perte_membre_actif, pas suspension',
    pg_temp.nb_journal(ue, 'perte_membre_actif') = 1 and pg_temp.nb_journal(ue, 'suspension') = 0);
  perform pg_temp.verifie('1g journal de C : perte_membre_actif, pas suspension',
    pg_temp.nb_journal(uc, 'perte_membre_actif') = 1 and pg_temp.nb_journal(uc, 'suspension') = 0);
  perform pg_temp.verifie('1h admin departemental suspendu perd son role',
    (select role::text from public.profils where id = uc) <> 'admin_departement');
  perform pg_temp.verifie('1i second passage : rien a faire, pas de doublon au journal',
    pg_temp.appelle(null, 'postgres', q_constat) = '0'
    and (select count(*) from public.journal_admin
          where action::text = 'perte_membre_actif'
            and cible_profil_id::text like '00000000-0000-0000-0000-0000000030%') = 2);
  perform pg_temp.verifie('1j suspension a la main avant le constat : journal suspension',
    pg_temp.nb_journal(ug, 'suspension') = 1 and pg_temp.nb_journal(ug, 'perte_membre_actif') = 0);

  update public.profils set statut = 'suspendu' where id = uf;
  perform pg_temp.verifie('1k suspension a la main apres un constat : journal suspension',
    pg_temp.nb_journal(uf, 'suspension') = 1 and pg_temp.nb_journal(uf, 'perte_membre_actif') = 0);

  update public.parametres set valeur = '0'::jsonb where cle = 'perte_membre_actif_mois';
  perform pg_temp.verifie('1l parametre a 0 refuse', pg_temp.appelle(null, 'postgres', q_constat) = 'ERR:55000');
  update public.parametres set valeur = '12'::jsonb where cle = 'perte_membre_actif_mois';

  -- ===== 2 : REACTIVATION APRES ARRIERES =====
  perform pg_temp.verifie('2a admin national : arrieres bloquent E',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_arr(ue)) = 'true');
  perform pg_temp.verifie('2b E voit son propre blocage',
    pg_temp.appelle(ue, 'authenticated', pg_temp.q_arr(ue)) = 'true');
  perform pg_temp.verifie('2c un tiers non habilite est refuse',
    pg_temp.appelle(ud, 'authenticated', pg_temp.q_arr(ue)) = 'ERR:42501');
  perform pg_temp.verifie('2d anon refuse',
    pg_temp.appelle(null, 'anon', pg_temp.q_arr(ue)) = 'ERR:42501');
  perform pg_temp.verifie('2e service_role refuse',
    pg_temp.appelle(null, 'service_role', pg_temp.q_arr(ue)) = 'ERR:42501');
  perform pg_temp.verifie('2f suspension a la main : rien ne bloque',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_arr(ug)) = 'false');
  perform pg_temp.verifie('2g membre jamais suspendu : rien ne bloque',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_arr(ud)) = 'false');
  perform pg_temp.verifie('2h reactivation de E refusee tant que des arrieres restent',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_react(ue)) = 'ERR:23514');
  perform pg_temp.verifie('2i E reste suspendu', pg_temp.statut(ue) = 'suspendu');
  perform pg_temp.verifie('2j suspension a la main avec arrieres : reactivation acceptee',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_react(ug)) = ug::text
    and pg_temp.statut(ug) = 'valide');

  perform pg_temp.couvre(ue, 1, 'SIM-R30-E2');
  perform pg_temp.verifie('2k arrieres payes : plus de blocage',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_arr(ue)) = 'false');
  perform pg_temp.verifie('2l reactivation de E acceptee apres paiement',
    pg_temp.appelle(ua, 'authenticated', pg_temp.q_react(ue)) = ue::text
    and pg_temp.statut(ue) = 'valide');
  perform pg_temp.verifie('2m journal de E : reactivation',
    pg_temp.nb_journal(ue, 'reactivation') = 1);
end $$;

-- ===============================================================
-- 3 : RENOUVELLEMENT DE LA CARTE
-- ===============================================================
do $$
declare
  auj constant date := (now() at time zone 'Africa/Porto-Novo')::date;
  q_ren constant text := $q$select debut::text || ' ' || fin::text from public.renouveler_adhesion()$q$;
  u1 constant uuid := pg_temp.u('11');
  u2 constant uuid := pg_temp.u('12');
  u3 constant uuid := pg_temp.u('13');
  u4 constant uuid := pg_temp.u('14');
  u5 constant uuid := pg_temp.u('15');
  u6 constant uuid := pg_temp.u('16');
  u7 constant uuid := pg_temp.u('17');
  u8 constant uuid := pg_temp.u('18');
  u9 constant uuid := pg_temp.u('19');
  v text;
  f_old date;
begin
  -- Refus
  perform pg_temp.verifie('3a sans identite refuse', pg_temp.appelle(null, 'authenticated', q_ren) = 'ERR:42501');
  perform pg_temp.verifie('3b anon refuse', pg_temp.appelle(null, 'anon', q_ren) = 'ERR:42501');
  perform pg_temp.verifie('3c service_role refuse', pg_temp.appelle(null, 'service_role', q_ren) = 'ERR:42501');
  perform pg_temp.verifie('3d membre en attente refuse', pg_temp.appelle(u9, 'authenticated', q_ren) = 'ERR:42501');
  perform pg_temp.verifie('3e membre suspendu refuse', pg_temp.appelle(u8, 'authenticated', q_ren) = 'ERR:42501');
  perform pg_temp.verifie('3f membre avec impayes refuse', pg_temp.appelle(u5, 'authenticated', q_ren) = 'ERR:23514');
  perform pg_temp.verifie('3g membre sans cotisation refuse', pg_temp.appelle(u6, 'authenticated', q_ren) = 'ERR:23514');
  perform pg_temp.verifie('3h membre sans carte : rien a renouveler', pg_temp.appelle(u7, 'authenticated', q_ren) = 'P0002' or pg_temp.appelle(u7, 'authenticated', q_ren) = 'ERR:P0002');
  perform pg_temp.verifie('3i demande a 31 jours de l''echeance refusee', pg_temp.appelle(u2, 'authenticated', q_ren) = 'ERR:23514');

  update public.parametres set valeur = '-1'::jsonb where cle = 'delai_renouvellement_jours';
  perform pg_temp.verifie('3j delai invalide refuse', pg_temp.appelle(u2, 'authenticated', q_ren) = 'ERR:55000');
  update public.parametres set valeur = '30'::jsonb where cle = 'delai_renouvellement_jours';

  perform pg_temp.verifie('3k les refus n''ont cree aucune carte',
    (select count(*) from public.adhesions where profil_id in (u2, u5, u6, u7, u8, u9)) = 4);

  -- Dans la fenetre des 30 jours : le debut est l'echeance de la carte actuelle
  select max(date_fin) into f_old from public.adhesions where profil_id = u1;
  v := pg_temp.appelle(u1, 'authenticated', q_ren);
  perform pg_temp.verifie('3l a 30 jours exactement : accepte, debut = echeance actuelle',
    f_old = auj + 30
    and v = (select date_debut::text || ' ' || date_fin::text
             from public.adhesions where profil_id = u1 and date_debut = f_old));
  perform pg_temp.verifie('3m carte creee : renouvellement, 0 FCFA, fin apres debut',
    (select count(*) from public.adhesions where profil_id = u1) = 2
    and (select type::text = 'renouvellement' and montant_fcfa = 0 and date_fin > date_debut
         from public.adhesions where profil_id = u1 and date_debut = f_old));
  perform pg_temp.verifie('3n double demande refusee, aucune carte en plus',
    pg_temp.appelle(u1, 'authenticated', q_ren) = 'ERR:23514'
    and (select count(*) from public.adhesions where profil_id = u1) = 2);

  -- Apres l'echeance : le debut est le jour de la demande
  v := pg_temp.appelle(u3, 'authenticated', q_ren);
  perform pg_temp.verifie('3o apres l''echeance : accepte, debut = aujourd''hui',
    v = (select date_debut::text || ' ' || date_fin::text
         from public.adhesions where profil_id = u3 and date_debut = auj)
    and (select count(*) from public.adhesions where profil_id = u3) = 2);
  perform pg_temp.verifie('3p double demande apres echeance refusee',
    pg_temp.appelle(u3, 'authenticated', q_ren) = 'ERR:23514'
    and (select count(*) from public.adhesions where profil_id = u3) = 2);

  -- Echeance aujourd'hui : debut = echeance = aujourd'hui
  select max(date_fin) into f_old from public.adhesions where profil_id = u4;
  v := pg_temp.appelle(u4, 'authenticated', q_ren);
  perform pg_temp.verifie('3q echeance aujourd''hui : debut = echeance = aujourd''hui',
    f_old = auj
    and v = (select date_debut::text || ' ' || date_fin::text
             from public.adhesions where profil_id = u4 and date_debut = auj)
    and (select count(*) from public.adhesions where profil_id = u4) = 2);
end $$;

-- ===============================================================
-- 4 : DROITS ET TACHE PLANIFIEE
-- ===============================================================
do $$
declare
  q_constat constant text := 'select public.constater_pertes_membre_actif()::text';
begin
  perform pg_temp.verifie('4a constat : anon refuse', pg_temp.appelle(null, 'anon', q_constat) = 'ERR:42501');
  perform pg_temp.verifie('4b constat : authenticated refuse',
    pg_temp.appelle(pg_temp.u('11'), 'authenticated', q_constat) = 'ERR:42501');
  perform pg_temp.verifie('4c constat : service_role refuse',
    pg_temp.appelle(null, 'service_role', q_constat) = 'ERR:42501');
  perform pg_temp.verifie('4d tache planifiee presente, active, chaque nuit a 01 h UTC',
    (select count(*) from cron.job
      where jobname = 'constater-pertes-membre-actif'
        and schedule = '0 1 * * *'
        and command = 'select public.constater_pertes_membre_actif()'
        and active) = 1);
end $$;

-- ===============================================================
-- 5 : DEUX ADMINISTRATEURS NATIONAUX EN DEFAUT
--     A (14 impayes) et B (12 impayes) : A est suspendu, B, dont le mois couvert est
--     le plus recent, est epargne comme dernier administrateur national actif.
-- ===============================================================
do $$
declare
  d_zou smallint; c_zou smallint; p_pres smallint; p_2 smallint;
  ua constant uuid := pg_temp.u('a1');
  ub constant uuid := pg_temp.u('b1');
  uc constant uuid := pg_temp.u('c1');
  q_constat constant text := 'select public.constater_pertes_membre_actif()::text';
begin
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;
  select id into p_2 from public.postes where confere_pouvoir order by id offset 1 limit 1;
  insert into public.postes (libelle, confere_pouvoir) values ('Poste test 30', true) returning id into p_2;

  insert into auth.users (id, aud, role, email)
  values (ub, 'authenticated', 'authenticated', 's30b@test.local');
  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
  values (ub, 'Test', 'B', 's30b@test.local', '0100003002', d_zou, c_zou);
  update public.profils set statut = 'valide' where id = ub;
  perform pg_temp.couvre(ub, 13, 'SIM-R30-B');
  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut)
  values (ub, p_2, 'national', null, current_date);

  perform pg_temp.verifie('5a deux administrateurs nationaux valides',
    (select role from public.profils where id = ub) = 'admin_national'
    and pg_temp.statut(ua) = 'valide' and pg_temp.statut(ub) = 'valide');
  perform pg_temp.verifie('5b constat : un seul suspendu',
    pg_temp.appelle(null, 'postgres', q_constat) = '1');
  perform pg_temp.verifie('5c A (mois couvert le plus ancien) suspendu, B epargne',
    pg_temp.statut(ua) = 'suspendu' and pg_temp.statut(ub) = 'valide');
  perform pg_temp.verifie('5d journal de A : perte_membre_actif',
    pg_temp.nb_journal(ua, 'perte_membre_actif') = 1 and pg_temp.nb_journal(ua, 'suspension') = 0);
  perform pg_temp.verifie('5e A suspendu perd son role',
    (select role::text from public.profils where id = ua) <> 'admin_national');
  perform pg_temp.verifie('5f second passage : B reste epargne',
    pg_temp.appelle(null, 'postgres', q_constat) = '0' and pg_temp.statut(ub) = 'valide');
  perform pg_temp.verifie('5g le serveur (postgres) reactive sans etre bloque par les arrieres',
    pg_temp.appelle(null, 'postgres', pg_temp.q_react(uc)) = uc::text
    and pg_temp.statut(uc) = 'valide');
end $$;

rollback;
