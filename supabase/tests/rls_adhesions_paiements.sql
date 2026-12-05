-- Test du lot 4 RLS : adhesions, paiements, quittances, petition_signatures.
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

create function pg_temp.compte(uid uuid, r text, q text)
returns bigint language plpgsql as $$
declare v bigint;
begin
  perform set_config('request.jwt.claims',
    case when uid is null then ''
         else json_build_object('sub', uid, 'role', r)::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), true);
  execute format('set local role %I', r);
  begin
    execute q into v;
  exception when others then
    v := -1;
  end;
  reset role;
  return v;
end $$;

-- Jeu de donnees : A = President national, B = President ATL,
-- D et H = membres ATL valides, I = membre ZOU valide sans mandat.
-- Chacun a une adhesion et un paiement confirme (donc une quittance) ;
-- D et I ont signe la petition, H non.
do $$
declare
  d_atl smallint; c_atl smallint; d_zou smallint; c_zou smallint; p_pres smallint;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  uh constant uuid := '00000000-0000-0000-0000-0000000000c2';
  ui constant uuid := '00000000-0000-0000-0000-0000000000e2';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into d_zou from public.departements where code = 'ZOU';
  select id into c_zou from public.communes where departement_id = d_zou order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (ua, 'authenticated', 'authenticated', 'a@test.local'),
    (ub, 'authenticated', 'authenticated', 'b@test.local'),
    (ud, 'authenticated', 'authenticated', 'd@test.local'),
    (uh, 'authenticated', 'authenticated', 'h@test.local'),
    (ui, 'authenticated', 'authenticated', 'i@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (ua, 'Test', 'A', 'a@test.local', '0100000001', d_atl, c_atl),
    (ub, 'Test', 'B', 'b@test.local', '0100000002', d_atl, c_atl),
    (ud, 'Test', 'D', 'd@test.local', '0100000004', d_atl, c_atl),
    (uh, 'Test', 'H', 'h@test.local', '0100000008', d_atl, c_atl),
    (ui, 'Test', 'I', 'i@test.local', '0100000009', d_zou, c_zou);

  update public.profils set statut = 'valide' where id in (ua, ub, ud, uh, ui);

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    (ua, p_pres, 'national', null, current_date),
    (ub, p_pres, 'departemental', d_atl, current_date);

  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay) values
    ('inscription', 2000, ud, 'SIM-R1'),
    ('inscription', 2000, uh, 'SIM-R2'),
    ('inscription', 2000, ui, 'SIM-R3');
  update public.paiements set statut = 'confirme'
    where reference_fedapay in ('SIM-R1', 'SIM-R2', 'SIM-R3');

  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
  values (ud, 'inscription', date '2027-01-10', date '2027-01-11', 2000,
    (select id from public.paiements where reference_fedapay = 'SIM-R1'));
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
  values (uh, 'inscription', date '2027-01-10', date '2027-01-11', 2000,
    (select id from public.paiements where reference_fedapay = 'SIM-R2'));
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
  values (ui, 'inscription', date '2027-01-10', date '2027-01-11', 2000,
    (select id from public.paiements where reference_fedapay = 'SIM-R3'));

  insert into public.petitions (titre, texte, active) values ('Petition R', 'Texte R', true);
  insert into public.petition_signatures (petition_id, profil_id) values
    ((select id from public.petitions where titre = 'Petition R'), ud),
    ((select id from public.petitions where titre = 'Petition R'), ui);
end $$;

-- ===== 1 : LECTURE PAR UN MEMBRE =====
do $$
declare
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  uh constant uuid := '00000000-0000-0000-0000-0000000000c2';
begin
  perform pg_temp.verifie('1a membre D voit 1 adhesion',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.adhesions$q$) = 1);
  perform pg_temp.verifie('1b membre D voit 1 paiement',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.paiements$q$) = 1);
  perform pg_temp.verifie('1c membre D voit 1 quittance',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.quittances$q$) = 1);
  perform pg_temp.verifie('1d membre D voit 1 signature',
    pg_temp.compte(ud, 'authenticated', $q$select count(*) from public.petition_signatures$q$) = 1);
  perform pg_temp.verifie('1e membre H voit 1 adhesion',
    pg_temp.compte(uh, 'authenticated', $q$select count(*) from public.adhesions$q$) = 1);
  perform pg_temp.verifie('1f membre H voit 1 paiement',
    pg_temp.compte(uh, 'authenticated', $q$select count(*) from public.paiements$q$) = 1);
  perform pg_temp.verifie('1g membre H voit 1 quittance',
    pg_temp.compte(uh, 'authenticated', $q$select count(*) from public.quittances$q$) = 1);
  perform pg_temp.verifie('1h membre H voit 0 signature',
    pg_temp.compte(uh, 'authenticated', $q$select count(*) from public.petition_signatures$q$) = 0);
end $$;

-- ===== 2 : LECTURE PAR L'ADMIN NATIONAL =====
do $$
declare
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
begin
  perform pg_temp.verifie('2a admin national voit les 3 adhesions',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.adhesions$q$) = 3);
  perform pg_temp.verifie('2b admin national voit les 3 paiements',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.paiements$q$) = 3);
  perform pg_temp.verifie('2c admin national voit les 3 quittances',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.quittances$q$) = 3);
  perform pg_temp.verifie('2d admin national voit les 2 signatures',
    pg_temp.compte(ua, 'authenticated', $q$select count(*) from public.petition_signatures$q$) = 2);
end $$;

-- ===== 3 : ADMIN DEPARTEMENTAL ET MEMBRE D'UN AUTRE DEPARTEMENT =====
do $$
declare
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ui constant uuid := '00000000-0000-0000-0000-0000000000e2';
begin
  perform pg_temp.verifie('3a admin ATL voit les 2 adhesions de son departement',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.adhesions$q$) = 2);
  perform pg_temp.verifie('3b admin ATL ne voit aucun paiement',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.paiements$q$) = 0);
  perform pg_temp.verifie('3c admin ATL ne voit aucune quittance',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.quittances$q$) = 0);
  perform pg_temp.verifie('3d admin ATL ne voit aucune signature',
    pg_temp.compte(ub, 'authenticated', $q$select count(*) from public.petition_signatures$q$) = 0);
  perform pg_temp.verifie('3e membre ZOU ne voit que sa propre adhesion',
    pg_temp.compte(ui, 'authenticated', $q$select count(*) from public.adhesions$q$) = 1);
end $$;

-- ===== 4 : ANON =====
do $$
declare
  r record; t text;
begin
  foreach t in array array['adhesions', 'paiements', 'quittances', 'petition_signatures'] loop
    select * into r from pg_temp.essai(null, 'anon', format('select id from public.%I', t));
    perform pg_temp.verifie(format('4 anon : %s ferme', t), r.etat = '42501');
  end loop;
end $$;

-- ===== 5 : COLONNES =====
do $$
declare
  r record;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$select reference_fedapay from public.paiements$q$);
  perform pg_temp.verifie('5a membre : reference_fedapay refusee', r.etat = '42501');
  select * into r from pg_temp.essai(ua, 'authenticated',
    $q$select reference_fedapay from public.paiements$q$);
  perform pg_temp.verifie('5b admin national : reference_fedapay refusee', r.etat = '42501');
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$select * from public.paiements$q$);
  perform pg_temp.verifie('5c select * sur paiements refuse', r.etat = '42501');
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$select id, type, statut, montant_fcfa, profil_id, confirme_le from public.paiements$q$);
  perform pg_temp.verifie('5d paiements : colonnes listees acceptees', r.etat = 'OK');
  select * into r from pg_temp.essai(ud, 'authenticated',
    $q$select id, numero, code_verification, pdf_path from public.quittances$q$);
  perform pg_temp.verifie('5e quittances : colonnes listees acceptees', r.etat = 'OK');
end $$;

-- ===== 6 : AUCUNE ECRITURE PAR L'API =====
do $$
declare
  r record; t text; u uuid; nom text;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  foreach u in array array[ud, ua] loop
    nom := case when u = ua then 'admin national' else 'membre' end;
    foreach t in array array['adhesions', 'paiements', 'quittances', 'petition_signatures'] loop
      select * into r from pg_temp.essai(u, 'authenticated', format('insert into public.%I default values', t));
      perform pg_temp.verifie(format('6 %s, %s : insert refuse', nom, t), r.etat = '42501');
      select * into r from pg_temp.essai(u, 'authenticated', format('update public.%I set id = id', t));
      perform pg_temp.verifie(format('6 %s, %s : update refuse', nom, t), r.etat = '42501');
      select * into r from pg_temp.essai(u, 'authenticated', format('delete from public.%I', t));
      perform pg_temp.verifie(format('6 %s, %s : delete refuse', nom, t), r.etat = '42501');
    end loop;
  end loop;
end $$;

-- ===== 7 : DROITS =====
do $$
begin
  perform pg_temp.verifie('7a authenticated : select sur les 4 tables',
    not exists (select 1 from unnest(array['adhesions', 'paiements', 'quittances', 'petition_signatures']) as x(t)
      where not has_any_column_privilege('authenticated', 'public.' || x.t, 'select')));
  perform pg_temp.verifie('7b authenticated : ni insert, ni update, ni delete, ni truncate',
    not exists (select 1 from unnest(array['adhesions', 'paiements', 'quittances', 'petition_signatures']) as x(t)
      where has_any_column_privilege('authenticated', 'public.' || x.t, 'insert')
         or has_any_column_privilege('authenticated', 'public.' || x.t, 'update')
         or has_table_privilege('authenticated', 'public.' || x.t, 'delete')
         or has_table_privilege('authenticated', 'public.' || x.t, 'truncate')));
  perform pg_temp.verifie('7c anon : aucun droit sur les 4 tables',
    not exists (select 1 from unnest(array['adhesions', 'paiements', 'quittances', 'petition_signatures']) as x(t)
      where has_any_column_privilege('anon', 'public.' || x.t, 'select')
         or has_any_column_privilege('anon', 'public.' || x.t, 'insert')
         or has_any_column_privilege('anon', 'public.' || x.t, 'update')
         or has_table_privilege('anon', 'public.' || x.t, 'delete')));
end $$;

rollback;