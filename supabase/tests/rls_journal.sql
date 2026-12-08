-- Test du lot 5 RLS : journal_admin (lecture reservee a l'admin national,
-- immuabilite pour tous les roles). Tout est annule a la fin (ROLLBACK).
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

-- Jeu de donnees : A = President national, B = President ATL, D = membre ATL valide.
do $$
declare
  d_atl smallint; c_atl smallint; p_pres smallint;
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;
  select id into p_pres from public.postes where confere_pouvoir order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (ua, 'authenticated', 'authenticated', 'a@test.local'),
    (ub, 'authenticated', 'authenticated', 'b@test.local'),
    (ud, 'authenticated', 'authenticated', 'd@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (ua, 'Test', 'A', 'a@test.local', '0100000001', d_atl, c_atl),
    (ub, 'Test', 'B', 'b@test.local', '0100000002', d_atl, c_atl),
    (ud, 'Test', 'D', 'd@test.local', '0100000004', d_atl, c_atl);

  update public.profils set statut = 'valide' where id in (ua, ub, ud);

  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id, date_debut) values
    (ua, p_pres, 'national', null, current_date),
    (ub, p_pres, 'departemental', d_atl, current_date);
end;
$$;

-- Controles du journal.
do $$
declare
  ua constant uuid := '00000000-0000-0000-0000-0000000000a1';
  ub constant uuid := '00000000-0000-0000-0000-0000000000b1';
  ud constant uuid := '00000000-0000-0000-0000-0000000000d1';
  total bigint;
begin
  perform pg_temp.verifie('0a ua est admin_national valide',
    (select role = 'admin_national' and statut = 'valide' from public.profils where id = ua));
  select count(*) into total from public.journal_admin;
  perform pg_temp.verifie('0b le journal contient des lignes', total > 0);
  perform pg_temp.verifie('1 admin national voit tout le journal',
    pg_temp.compte(ua, 'authenticated', 'select count(*) from public.journal_admin') = total);
  perform pg_temp.verifie('2 admin departement ne voit rien',
    pg_temp.compte(ub, 'authenticated', 'select count(*) from public.journal_admin') = 0);
  perform pg_temp.verifie('3 simple membre ne voit rien',
    pg_temp.compte(ud, 'authenticated', 'select count(*) from public.journal_admin') = 0);
  perform pg_temp.verifie('4 anon : lecture refusee',
    (pg_temp.essai(null, 'anon', 'select 1 from public.journal_admin')).etat = '42501');
  perform pg_temp.verifie('5 service_role : lecture refusee',
    (pg_temp.essai(null, 'service_role', 'select 1 from public.journal_admin')).etat = '42501');
  perform pg_temp.verifie('6a admin national : insertion refusee',
    (pg_temp.essai(ua, 'authenticated', $q$insert into public.journal_admin (action) values ('validation')$q$)).etat = '42501');
  perform pg_temp.verifie('6b admin national : modification refusee',
    (pg_temp.essai(ua, 'authenticated', 'update public.journal_admin set action = action')).etat = '42501');
  perform pg_temp.verifie('6c admin national : suppression refusee',
    (pg_temp.essai(ua, 'authenticated', 'delete from public.journal_admin')).etat = '42501');
  perform pg_temp.verifie('7 service_role : insertion refusee',
    (pg_temp.essai(null, 'service_role', $q$insert into public.journal_admin (action) values ('validation')$q$)).etat = '42501');
  perform pg_temp.verifie('8a postgres : modification bloquee par le trigger',
    (pg_temp.essai(null, 'postgres', 'update public.journal_admin set action = action')).etat = '42501');
  perform pg_temp.verifie('8b postgres : suppression bloquee par le trigger',
    (pg_temp.essai(null, 'postgres', 'delete from public.journal_admin')).etat = '42501');
  perform pg_temp.verifie('8c postgres : truncate bloque par le trigger',
    (pg_temp.essai(null, 'postgres', 'truncate public.journal_admin')).etat = '42501');
end;
$$;

rollback;