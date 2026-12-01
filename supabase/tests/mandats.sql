-- Test de la migration 3 : mandats de bureau et synchronisation du role.
-- Tout est annule a la fin (rollback).
begin;

create function pg_temp.pid(e text) returns uuid
language sql as 'select id from public.profils where email = e';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1', 'p1@test.local'),
  ('00000000-0000-0000-0000-0000000000d2', 'p2@test.local'),
  ('00000000-0000-0000-0000-0000000000d3', 'p3@test.local'),
  ('00000000-0000-0000-0000-0000000000d4', 'p4@test.local');

-- p1, p2, p4 : Atlantique ; p3 : Zou
insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select v.id::uuid, 'Test', v.prenom, v.email, v.tel, d.id, c.id
from (values
  ('00000000-0000-0000-0000-0000000000d1', 'Un',     'p1@test.local', '0100000011', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000d2', 'Deux',   'p2@test.local', '0100000012', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000d3', 'Trois',  'p3@test.local', '0100000013', 'ZOU', 'Bohicon'),
  ('00000000-0000-0000-0000-0000000000d4', 'Quatre', 'p4@test.local', '0100000014', 'ATL', 'Abomey-Calavi')
) as v(id, prenom, email, tel, dept, commune)
join public.departements d on d.code = v.dept
join public.communes c on c.departement_id = d.id and c.nom = v.commune;

-- p1, p2, p3 validees ; p4 reste en attente
update public.profils set statut = 'valide'
 where email in ('p1@test.local', 'p2@test.local', 'p3@test.local');

do $$
declare
  v_atl smallint := (select id from public.departements where code = 'ATL');
  v_pres smallint := (select id from public.postes where ordre = 1);
  v_vp smallint := (select id from public.postes where ordre = 2);
  v_sg smallint := (select id from public.postes where ordre = 3);
begin
  -- 1. Président national -> admin_national
  insert into public.mandats_bureau (profil_id, poste_id, niveau)
  values (pg_temp.pid('p1@test.local'), v_pres, 'national');
  if (select role from public.profils where email = 'p1@test.local') is distinct from 'admin_national'
     or (select perimetre_departement_id from public.profils where email = 'p1@test.local') is not null then
    raise exception 'ECHEC 1 : p1 devrait etre admin_national sans perimetre';
  end if;
  raise notice 'OK 1 : President national -> admin_national';

  -- 2. Président départemental -> admin_departement avec perimetre
  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
  values (pg_temp.pid('p2@test.local'), v_pres, 'departemental', v_atl);
  if (select role from public.profils where email = 'p2@test.local') is distinct from 'admin_departement'
     or (select perimetre_departement_id from public.profils where email = 'p2@test.local') is distinct from v_atl then
    raise exception 'ECHEC 2 : p2 devrait etre admin_departement de ATL';
  end if;
  raise notice 'OK 2 : President departemental -> admin_departement (perimetre ATL)';

  -- 3. Cumul d'un poste national et d'un poste départemental : admin_national l'emporte
  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
  values (pg_temp.pid('p1@test.local'), v_sg, 'departemental', v_atl);
  if (select role from public.profils where email = 'p1@test.local') is distinct from 'admin_national' then
    raise exception 'ECHEC 3 : p1 devrait rester admin_national';
  end if;
  raise notice 'OK 3 : cumul de postes, admin_national conserve';

  -- 4. Deux Présidents nationaux en cours : refuse
  begin
    insert into public.mandats_bureau (profil_id, poste_id, niveau)
    values (pg_temp.pid('p3@test.local'), v_pres, 'national');
    raise exception 'ECHEC 4 : deuxieme President national accepte';
  exception when unique_violation then
    raise notice 'OK 4 : un seul titulaire par poste et par bureau';
  end;

  -- 5. Deux postes au meme niveau pour une personne : refuse
  begin
    insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
    values (pg_temp.pid('p2@test.local'), v_vp, 'departemental', v_atl);
    raise exception 'ECHEC 5 : deux postes au meme niveau acceptes';
  exception when unique_violation then
    raise notice 'OK 5 : un seul poste par personne et par niveau';
  end;

  -- 6. Membre non valide : refuse
  begin
    insert into public.mandats_bureau (profil_id, poste_id, niveau)
    values (pg_temp.pid('p4@test.local'), v_vp, 'national');
    raise exception 'ECHEC 6 : mandat accorde a un membre non valide';
  exception when check_violation then
    raise notice 'OK 6 : membre non valide refuse';
  end;

  -- 7. Bureau d'un autre département : refuse
  begin
    insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
    values (pg_temp.pid('p3@test.local'), v_vp, 'departemental', v_atl);
    raise exception 'ECHEC 7 : mandat dans le bureau d''un autre departement accepte';
  exception when check_violation then
    raise notice 'OK 7 : seul le bureau de son departement est permis';
  end;

  -- 8. Un mandat existant ne peut changer que sa date de fin
  begin
    update public.mandats_bureau set poste_id = v_vp
     where profil_id = pg_temp.pid('p2@test.local') and date_fin is null;
    raise exception 'ECHEC 8 : poste d''un mandat modifie';
  exception when check_violation then
    raise notice 'OK 8 : mandat non modifiable hors date de fin';
  end;

  -- 9. Fin du mandat -> retour a membre
  update public.mandats_bureau set date_fin = current_date
   where profil_id = pg_temp.pid('p2@test.local') and poste_id = v_pres;
  if (select role from public.profils where email = 'p2@test.local') is distinct from 'membre'
     or (select perimetre_departement_id from public.profils where email = 'p2@test.local') is not null then
    raise exception 'ECHEC 9 : p2 devrait etre redevenu membre';
  end if;
  raise notice 'OK 9 : fin de mandat -> role membre';

  -- 10. Suspension puis reactivation
  update public.profils set statut = 'suspendu' where email = 'p1@test.local';
  if (select role from public.profils where email = 'p1@test.local') is distinct from 'membre' then
    raise exception 'ECHEC 10a : p1 suspendu devrait etre membre';
  end if;
  update public.profils set statut = 'valide' where email = 'p1@test.local';
  if (select role from public.profils where email = 'p1@test.local') is distinct from 'admin_national' then
    raise exception 'ECHEC 10b : p1 reactive devrait redevenir admin_national';
  end if;
  raise notice 'OK 10 : suspension retire le role, reactivation le rend';

  -- 11. Le poste cesse de conferer le pouvoir
  update public.postes set confere_pouvoir = false where id = v_pres;
  if (select role from public.profils where email = 'p1@test.local') is distinct from 'membre' then
    raise exception 'ECHEC 11 : p1 devrait etre membre';
  end if;
  raise notice 'OK 11 : changement de confere_pouvoir repercute';
end $$;

rollback;