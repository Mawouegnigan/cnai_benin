-- Test de la migration 29 : situation de cotisation du membre.
-- Tout est annule a la fin (ROLLBACK).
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

-- Resultat du calcul sous la forme « impayes situation ».
create function pg_temp.calcul(dernier date, courant date)
returns text language sql as $$
  select coalesce(mois_impayes::text, '-') || ' ' || situation::text
  from public.calculer_situation_cotisation(dernier, courant)
$$;

-- Jeu de donnees : A = President national (ZOU), B = President ATL, C = membre sans
-- cotisation, D = 3 mois impayes, E = suspendu (12 mois), G = membre ZOU (1 mois),
-- H = en attente.
do $$
declare
  d_atl smallint; c_atl smallint; d_zou smallint; c_zou smallint; p_pres smallint;
  ua constant uuid := '00000000-0000-0000-0000-0000000029a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000029b1';
  uc constant uuid := '00000000-0000-0000-0000-0000000029c1';
  ud constant uuid := '00000000-0000-0000-0000-0000000029d1';
  ue constant uuid := '00000000-0000-0000-0000-0000000029e1';
  ug constant uuid := '00000000-0000-0000-0000-0000000029f1';
  uh constant uuid := '00000000-0000-0000-0000-0000000029f2';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (ua, 'authenticated', 'authenticated', 's29a@test.local'),
    (ub, 'authenticated', 'authenticated', 's29b@test.local'),
    (uc, 'authenticated', 'authenticated', 's29c@test.local'),
    (ud, 'authenticated', 'authenticated', 's29d@test.local'),
    (ue, 'authenticated', 'authenticated', 's29e@test.local'),
    (ug, 'authenticated', 'authenticated', 's29g@test.local'),
    (uh, 'authenticated', 'authenticated', 's29h@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (ua, 'Test', 'A', 's29a@test.local', '0100002901', d_zou, c_zou),
    (ub, 'Test', 'B', 's29b@test.local', '0100002902', d_atl, c_atl),
    (uc, 'Test', 'C', 's29c@test.local', '0100002903', d_atl, c_atl),
    (ud, 'Test', 'D', 's29d@test.local', '0100002904', d_atl, c_atl),
    (ue, 'Test', 'E', 's29e@test.local', '0100002905', d_atl, c_atl),
    (ug, 'Test', 'G', 's29g@test.local', '0100002906', d_zou, c_zou),
    (uh, 'Test', 'H', 's29h@test.local', '0100002907', d_atl, c_atl);

  update public.profils set statut = 'valide' where id in (ua, ub, uc, ud, ue, ug);

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    (ua, p_pres, 'national', null, current_date),
    (ub, p_pres, 'departemental', d_atl, current_date);

  update public.profils set statut = 'suspendu' where id = ue;
end $$;

-- Mois passes : le trigger d'enregistrement est desactive le temps de la mise en place
-- (annule par le ROLLBACK), puis les mois sont inseres a la main.
alter table public.paiements disable trigger paiements_zz_enregistrer_cotisations;

do $$
declare
  m0 date := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;
  x record;
  pid uuid;
begin
  for x in
    select * from (values
      ('00000000-0000-0000-0000-0000000029b1'::uuid, 0, 'SIM-S29-B'),
      ('00000000-0000-0000-0000-0000000029d1'::uuid, 4, 'SIM-S29-D'),
      ('00000000-0000-0000-0000-0000000029e1'::uuid, 13, 'SIM-S29-E'),
      ('00000000-0000-0000-0000-0000000029f1'::uuid, 2, 'SIM-S29-G')
    ) as v(profil, recul, ref)
  loop
    insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
    values ('cotisation', 500, x.profil, x.ref, true, 1)
    returning id into pid;
    update public.paiements set statut = 'confirme' where id = pid;
    insert into public.cotisations (profil_id, mois, paiement_id)
    values (x.profil, (m0 - make_interval(months => x.recul))::date, pid);
  end loop;
end $$;

alter table public.paiements enable trigger paiements_zz_enregistrer_cotisations;

do $$
declare
  ua constant uuid := '00000000-0000-0000-0000-0000000029a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000029b1';
  uc constant uuid := '00000000-0000-0000-0000-0000000029c1';
  ud constant uuid := '00000000-0000-0000-0000-0000000029d1';
  ue constant uuid := '00000000-0000-0000-0000-0000000029e1';
  dec constant date := '2026-12-01';
  m0 date := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;
  q_calc constant text := 'select count(*) from public.calculer_situation_cotisation(null, ''2026-12-01'')';
  q_membre text;
  q_moi constant text := $q$select coalesce(mois_impayes::text, '-') || ' ' || situation::text
                             from public.ma_situation_cotisation()$q$;
  q_admin constant text := $q$select string_agg(
      right(profil_id::text, 2) || ':' || coalesce(mois_impayes::text, '-') || ':' || situation::text,
      ',' order by right(profil_id::text, 2))
    from public.situations_cotisation_admin()$q$;
begin
  q_membre := format($q$select coalesce(mois_impayes::text, '-') || ' ' || situation::text
                        from public.situation_cotisation_membre(%L)$q$, ud);

  -- ===== 0 : MISE EN PLACE =====
  perform pg_temp.verifie('0a roles synchronises depuis les mandats',
    (select role from public.profils where id = ua) = 'admin_national'
    and (select role from public.profils where id = ub) = 'admin_departement');
  perform pg_temp.verifie('0b quatre mois couverts exactement',
    (select count(*) from public.cotisations
      where profil_id::text like '00000000-0000-0000-0000-0000000029%') = 4);

  -- ===== 1 : CALCUL (mois courant fixe) =====
  perform pg_temp.verifie('1a mois precedent couvert : a jour', pg_temp.calcul('2026-11-01', dec) = '0 a_jour');
  perform pg_temp.verifie('1b mois courant couvert : a jour', pg_temp.calcul('2026-12-01', dec) = '0 a_jour');
  perform pg_temp.verifie('1c paiement d''avance : a jour', pg_temp.calcul('2027-03-01', dec) = '0 a_jour');
  perform pg_temp.verifie('1d 1 mois impaye : a regulariser', pg_temp.calcul('2026-10-01', dec) = '1 a_regulariser');
  perform pg_temp.verifie('1e 2 mois impayes : en retard', pg_temp.calcul('2026-09-01', dec) = '2 en_retard');
  perform pg_temp.verifie('1f 5 mois impayes : en retard', pg_temp.calcul('2026-06-01', dec) = '5 en_retard');
  perform pg_temp.verifie('1g 6 mois impayes : retard prolonge', pg_temp.calcul('2026-05-01', dec) = '6 en_retard_prolonge');
  perform pg_temp.verifie('1h changement d''annee', pg_temp.calcul('2026-11-01', '2027-01-01') = '1 a_regulariser');
  perform pg_temp.verifie('1i aucun mois couvert : sans cotisation', pg_temp.calcul(null, dec) = '- sans_cotisation');

  update public.parametres set valeur = '1'::jsonb where cle = 'seuil_retard_mois';
  perform pg_temp.verifie('1j seuil a 1 : 1 mois impaye = en retard', pg_temp.calcul('2026-10-01', dec) = '1 en_retard');
  perform pg_temp.verifie('1k seuil a 1 : 0 impaye reste a jour', pg_temp.calcul('2026-11-01', dec) = '0 a_jour');
  update public.parametres set valeur = '0'::jsonb where cle = 'seuil_retard_mois';
  perform pg_temp.verifie('1l seuil a 0 refuse', pg_temp.appelle(null, 'postgres', q_calc) = 'ERR:55000');
  update public.parametres set valeur = '6'::jsonb where cle = 'seuil_retard_mois';
  perform pg_temp.verifie('1m seuil prolonge non superieur refuse', pg_temp.appelle(null, 'postgres', q_calc) = 'ERR:55000');
  update public.parametres set valeur = '2'::jsonb where cle = 'seuil_retard_mois';
  perform pg_temp.verifie('1n mois courant vide refuse', pg_temp.appelle(null, 'postgres',
    'select count(*) from public.calculer_situation_cotisation(null, null)') = 'ERR:22023');

  -- ===== 2 : DROITS =====
  perform pg_temp.verifie('2a anon : calcul refuse', pg_temp.appelle(null, 'anon', q_calc) = 'ERR:42501');
  perform pg_temp.verifie('2b authenticated : calcul refuse', pg_temp.appelle(uc, 'authenticated', q_calc) = 'ERR:42501');
  perform pg_temp.verifie('2c service_role : calcul refuse', pg_temp.appelle(null, 'service_role', q_calc) = 'ERR:42501');
  perform pg_temp.verifie('2d anon : situation d''un membre refusee', pg_temp.appelle(null, 'anon', q_membre) = 'ERR:42501');
  perform pg_temp.verifie('2e authenticated : situation d''un membre refusee', pg_temp.appelle(ua, 'authenticated', q_membre) = 'ERR:42501');
  perform pg_temp.verifie('2f anon : ma situation refusee', pg_temp.appelle(null, 'anon', q_moi) = 'ERR:42501');
  perform pg_temp.verifie('2g service_role : ma situation refusee', pg_temp.appelle(null, 'service_role', q_moi) = 'ERR:42501');
  perform pg_temp.verifie('2h anon : liste admin refusee', pg_temp.appelle(null, 'anon', q_admin) = 'ERR:42501');
  perform pg_temp.verifie('2i service_role : liste admin refusee', pg_temp.appelle(null, 'service_role', q_admin) = 'ERR:42501');

  -- ===== 3 : SERVEUR =====
  perform pg_temp.verifie('3a service_role lit la situation d''un membre',
    pg_temp.appelle(null, 'service_role', q_membre) = '3 en_retard');
  perform pg_temp.verifie('3b membre inconnu', pg_temp.appelle(null, 'service_role',
    'select situation from public.situation_cotisation_membre(gen_random_uuid())') = 'ERR:P0002');
  perform pg_temp.verifie('3c membre vide', pg_temp.appelle(null, 'service_role',
    'select situation from public.situation_cotisation_membre(null)') = 'ERR:P0002');

  -- ===== 4 : MEMBRE CONNECTE =====
  perform pg_temp.verifie('4a membre sans cotisation', pg_temp.appelle(uc, 'authenticated', q_moi) = '- sans_cotisation');
  perform pg_temp.verifie('4b membre en retard', pg_temp.appelle(ud, 'authenticated', q_moi) = '3 en_retard');
  perform pg_temp.verifie('4c dernier mois couvert', pg_temp.appelle(ud, 'authenticated',
    'select dernier_mois_couvert from public.ma_situation_cotisation()')
      = ((m0 - interval '4 months')::date)::text);
  perform pg_temp.verifie('4d membre suspendu voit sa situation',
    pg_temp.appelle(ue, 'authenticated', q_moi) = '12 en_retard_prolonge');
  perform pg_temp.verifie('4e sans identite refuse', pg_temp.appelle(null, 'authenticated', q_moi) = 'ERR:42501');

  -- ===== 5 : LISTE DES ADMINS =====
  perform pg_temp.verifie('5a admin national : tous sauf lui-meme',
    pg_temp.appelle(ua, 'authenticated', q_admin)
      = 'b1:0:a_jour,c1:-:sans_cotisation,d1:3:en_retard,e1:12:en_retard_prolonge,f1:1:a_regulariser');
  perform pg_temp.verifie('5b admin ATL : son departement seulement',
    pg_temp.appelle(ub, 'authenticated', q_admin)
      = 'c1:-:sans_cotisation,d1:3:en_retard,e1:12:en_retard_prolonge');
  perform pg_temp.verifie('5c simple membre refuse', pg_temp.appelle(uc, 'authenticated', q_admin) = 'ERR:42501');
  perform pg_temp.verifie('5d membre suspendu refuse', pg_temp.appelle(ue, 'authenticated', q_admin) = 'ERR:42501');
  perform pg_temp.verifie('5e sans identite refuse', pg_temp.appelle(null, 'authenticated', q_admin) = 'ERR:42501');
  update public.profils set statut = 'suspendu' where id = ub;
  perform pg_temp.verifie('5f admin suspendu refuse', pg_temp.appelle(ub, 'authenticated', q_admin) = 'ERR:42501');
end $$;

rollback;
