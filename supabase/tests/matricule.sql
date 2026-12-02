-- Test de la migration 2 : matricule et contraintes de profils.
-- Le compteur de matricule est NATIONAL : une seule serie de numeros pour tout le pays.
-- Tout est annule a la fin (rollback).
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'a1@test.local'),
  ('00000000-0000-0000-0000-0000000000a2', 'a2@test.local'),
  ('00000000-0000-0000-0000-0000000000b1', 'b1@test.local'),
  ('00000000-0000-0000-0000-0000000000c1', 'c1@test.local');

-- a1, a2, c1 : Atlantique (Abomey-Calavi) ; b1 : Zou (Bohicon)
insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select v.id::uuid, 'Test', v.prenom, v.email, v.tel, d.id, c.id
from (values
  ('00000000-0000-0000-0000-0000000000a1', 'Un',     'a1@test.local', '0100000001', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000a2', 'Deux',   'a2@test.local', '0100000002', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000b1', 'Trois',  'b1@test.local', '0100000003', 'ZOU', 'Bohicon'),
  ('00000000-0000-0000-0000-0000000000c1', 'Quatre', 'c1@test.local', '0100000004', 'ATL', 'Abomey-Calavi')
) as v(id, prenom, email, tel, dept, commune)
join public.departements d on d.code = v.dept
join public.communes c on c.departement_id = d.id and c.nom = v.commune;

-- Validation dans l'ordre : a1, a2, b1
update public.profils set statut = 'valide' where id = '00000000-0000-0000-0000-0000000000a1';
update public.profils set statut = 'valide' where id = '00000000-0000-0000-0000-0000000000a2';
update public.profils set statut = 'valide' where id = '00000000-0000-0000-0000-0000000000b1';

select email, statut, matricule from public.profils order by email;

do $$
begin
  -- 1. Numerotation NATIONALE : le numero ne repart pas a 1 par departement
  if (select matricule from public.profils where email = 'a1@test.local') is distinct from 'CNAI-ATL-0001' then
    raise exception 'ECHEC : a1 devrait avoir CNAI-ATL-0001';
  end if;
  if (select matricule from public.profils where email = 'a2@test.local') is distinct from 'CNAI-ATL-0002' then
    raise exception 'ECHEC : a2 devrait avoir CNAI-ATL-0002';
  end if;
  if (select matricule from public.profils where email = 'b1@test.local') is distinct from 'CNAI-ZOU-0003' then
    raise exception 'ECHEC : b1 devrait avoir CNAI-ZOU-0003';
  end if;
  raise notice 'OK 1 : numerotation nationale (compteur unique)';

  -- 2. Matricule immuable
  begin
    update public.profils set matricule = 'CNAI-ATL-9999' where email = 'a1@test.local';
    raise exception 'ECHEC : le matricule a pu etre modifie';
  exception when check_violation then
    raise notice 'OK 2 : matricule immuable';
  end;

  -- 3. Matricule non saisissable a la main
  begin
    update public.profils set matricule = 'CNAI-ATL-0100' where email = 'c1@test.local';
    raise exception 'ECHEC : matricule saisi a la main accepte';
  exception when check_violation then
    raise notice 'OK 3 : matricule non saisissable a la main';
  end;

  -- 4. Commune qui n'appartient pas au departement
  begin
    update public.profils
       set commune_id = (select id from public.communes where nom = 'Bohicon')
     where email = 'c1@test.local';
    raise exception 'ECHEC : commune incoherente acceptee';
  exception when foreign_key_violation then
    raise notice 'OK 4 : commune / departement coherents';
  end;

  -- 5. Telephone invalide
  begin
    update public.profils set telephone = '12345' where email = 'c1@test.local';
    raise exception 'ECHEC : telephone invalide accepte';
  exception when check_violation then
    raise notice 'OK 5 : format du telephone controle';
  end;

  -- 6. Role admin_departement sans perimetre
  begin
    update public.profils set role = 'admin_departement' where email = 'c1@test.local';
    raise exception 'ECHEC : admin sans perimetre accepte';
  exception when check_violation then
    raise notice 'OK 6 : role et perimetre coherents';
  end;
end $$;

rollback;