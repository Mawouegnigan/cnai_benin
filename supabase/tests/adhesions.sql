-- Test de la migration 5 : adhesions.
-- Tout est annule a la fin (rollback).
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1', 'd1@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select '00000000-0000-0000-0000-0000000000d1'::uuid, 'Test', 'Adhesion', 'd1@test.local', '0100000011', d.id, c.id
from public.departements d
join public.communes c on c.departement_id = d.id and c.nom = 'Abomey-Calavi'
where d.code = 'ATL';

do $$
declare
  v_id uuid;
  v_profil constant uuid := '00000000-0000-0000-0000-0000000000d1';
begin
  -- 1. date_fin calculee a 12 mois, meme si une autre valeur est fournie
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa)
  values (v_profil, 'inscription', date '2027-01-10', date '2027-01-11', 2000)
  returning id into v_id;
  if (select date_fin from public.adhesions where id = v_id) is distinct from date '2028-01-10' then
    raise exception 'ECHEC : date_fin devrait etre 2028-01-10';
  end if;
  raise notice 'OK 1 : date_fin = date_debut + 12 mois, valeur fournie ecrasee';

  -- 2. annee generee depuis date_debut
  if (select annee from public.adhesions where id = v_id) is distinct from 2027::smallint then
    raise exception 'ECHEC : annee devrait etre 2027';
  end if;
  raise notice 'OK 2 : annee deduite de date_debut';

  -- 3. une seule adhesion par membre et par annee
  begin
    insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa)
    values (v_profil, 'renouvellement', date '2027-06-01', date '2028-06-01', 2000);
    raise exception 'ECHEC : deuxieme adhesion la meme annee acceptee';
  exception when unique_violation then
    raise notice 'OK 3 : une seule adhesion par membre et par annee';
  end;

  -- 4. renouvellement l'annee suivante accepte
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa)
  values (v_profil, 'renouvellement', date '2028-01-10', date '2028-01-11', 2000);
  if (select count(*) from public.adhesions where profil_id = v_profil) <> 2 then
    raise exception 'ECHEC : le renouvellement devrait etre accepte';
  end if;
  raise notice 'OK 4 : renouvellement accepte l''annee suivante';

  -- 5. montant negatif refuse
  begin
    insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa)
    values (v_profil, 'renouvellement', date '2030-01-10', date '2031-01-10', -1);
    raise exception 'ECHEC : montant negatif accepte';
  exception when check_violation then
    raise notice 'OK 5 : montant negatif refuse';
  end;

  -- 6. date_fin doit rester apres date_debut (modification)
  begin
    update public.adhesions set date_fin = date_debut where id = v_id;
    raise exception 'ECHEC : date_fin egale a date_debut acceptee';
  exception when check_violation then
    raise notice 'OK 6 : date_fin posterieure a date_debut';
  end;

  -- 7. la duree suit le parametre duree_adhesion_mois
  update public.parametres set valeur = '6'::jsonb where cle = 'duree_adhesion_mois';
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa)
  values (v_profil, 'renouvellement', date '2029-01-10', date '2029-01-11', 2000)
  returning id into v_id;
  if (select date_fin from public.adhesions where id = v_id) is distinct from date '2029-07-10' then
    raise exception 'ECHEC : avec 6 mois, date_fin devrait etre 2029-07-10';
  end if;
  raise notice 'OK 7 : la duree suit le parametre duree_adhesion_mois';

  -- 8. aucun droit direct pour anon et authenticated
  if has_table_privilege('anon', 'public.adhesions', 'select')
     or has_table_privilege('authenticated', 'public.adhesions', 'delete')
     or has_table_privilege('authenticated', 'public.adhesions', 'insert') then
    raise exception 'ECHEC : adhesions accessible a l''API';
  end if;
  raise notice 'OK 8 : adhesions fermee a l''API';
end $$;

rollback;