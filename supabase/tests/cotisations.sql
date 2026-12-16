-- Test de la migration 27 : cotisations mensuelles (structure).
-- Style des tests de paiement : tout est annule a la fin (ROLLBACK).
-- Les paiements de cotisation sont inseres directement (role postgres) : la fonction
-- de creation arrive a la migration 28. Les mois couverts sont enregistres par le
-- trigger a la confirmation du paiement.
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

do $$
declare
  u1 constant uuid := '00000000-0000-0000-0000-0000000000c1';
  u2 constant uuid := '00000000-0000-0000-0000-0000000000c2';
  d_atl smallint;
  c_atl smallint;
  m0 date;
  pid1 uuid;
  pid3 uuid;
  e record;
begin
  -- Jeu de donnees : deux membres (u1 pour les cotisations, u2 pour l'inscription).
  select id into d_atl from public.departements where code = 'ATL';
  select id into c_atl from public.communes where departement_id = d_atl order by id limit 1;

  insert into auth.users (id, aud, role, email) values
    (u1, 'authenticated', 'authenticated', 'c1@test.local'),
    (u2, 'authenticated', 'authenticated', 'c2@test.local');

  insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id) values
    (u1, 'Test', 'C1', 'c1@test.local', '0100000031', d_atl, c_atl),
    (u2, 'Test', 'C2', 'c2@test.local', '0100000032', d_atl, c_atl);

  -- Mois courant, calcule comme le trigger (fuseau du Benin)
  m0 := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;

  -- ===== 1 : DROITS (la table est fermee a l'API) =====
  perform pg_temp.verifie('1a anon : lecture de cotisations refusee',
    (pg_temp.essai(null, 'anon', 'select 1 from public.cotisations')).etat = '42501');
  perform pg_temp.verifie('1b authenticated : lecture de cotisations refusee',
    (pg_temp.essai(u1, 'authenticated', 'select 1 from public.cotisations')).etat = '42501');
  perform pg_temp.verifie('1c service_role : lecture de cotisations refusee',
    (pg_temp.essai(null, 'service_role', 'select 1 from public.cotisations')).etat = '42501');
  perform pg_temp.verifie('1d service_role : insertion dans cotisations refusee',
    (pg_temp.essai(null, 'service_role',
      format('insert into public.cotisations (profil_id, mois, paiement_id) values (%L, %L, gen_random_uuid())', u1, '2030-01-01'))).etat = '42501');
  perform pg_temp.verifie('1e la securite par ligne est activee',
    (select relrowsecurity from pg_class where oid = 'public.cotisations'::regclass));

  -- ===== 2 : COHERENCE DE nb_mois =====
  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay) values (%L, 500, %L, %L)', 'cotisation', u1, 'SIM-X-1'));
  perform pg_temp.verifie('2a cotisation sans nb_mois refusee',
    e.etat = '23514' and e.msg like '%paiements_nb_mois_coherent%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, nb_mois) values (%L, 500, %L, %L, 2)', 'renouvellement', u1, 'SIM-X-2'));
  perform pg_temp.verifie('2b renouvellement avec nb_mois refuse',
    e.etat = '23514' and e.msg like '%paiements_nb_mois_coherent%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, nb_mois) values (%L, 500, %L, %L, 0)', 'cotisation', u1, 'SIM-X-3'));
  perform pg_temp.verifie('2c nb_mois a zero refuse',
    e.etat = '23514' and e.msg like '%paiements_nb_mois_check%');

  -- ===== 3 : PREMIERE COTISATION (3 mois) =====
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
  values ('cotisation', 1500, u1, 'SIM-COT-1', true, 3)
  returning id into pid1;

  perform pg_temp.verifie('3a aucun mois couvert avant la confirmation',
    (select count(*) from public.cotisations where profil_id = u1) = 0);

  update public.paiements set statut = 'confirme' where id = pid1;

  perform pg_temp.verifie('3b trois mois couverts apres la confirmation',
    (select count(*) from public.cotisations where profil_id = u1) = 3);
  perform pg_temp.verifie('3c mois consecutifs a partir du mois courant',
    (select array_agg(mois order by mois) from public.cotisations where profil_id = u1)
      = array[m0, (m0 + interval '1 month')::date, (m0 + interval '2 months')::date]);
  perform pg_temp.verifie('3d les trois mois sont rattaches au paiement',
    (select count(*) from public.cotisations where profil_id = u1 and paiement_id = pid1) = 3);
  perform pg_temp.verifie('3e une seule quittance COT pour le paiement de trois mois',
    (select count(*) from public.quittances q
       where q.paiement_id = pid1 and q.type = 'cotisation' and q.numero like 'QT-%-COT-%') = 1);

  -- ===== 4 : SECONDE COTISATION (2 mois, a la suite) =====
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
  values ('cotisation', 1000, u1, 'SIM-COT-2', true, 2);
  update public.paiements set statut = 'confirme' where reference_fedapay = 'SIM-COT-2';

  perform pg_temp.verifie('4a cinq mois couverts au total',
    (select count(*) from public.cotisations where profil_id = u1) = 5);
  perform pg_temp.verifie('4b les deux nouveaux mois suivent le dernier mois couvert',
    (select array_agg(c.mois order by c.mois) from public.cotisations c
       join public.paiements p on p.id = c.paiement_id
      where c.profil_id = u1 and p.reference_fedapay = 'SIM-COT-2')
      = array[(m0 + interval '3 months')::date, (m0 + interval '4 months')::date]);
  perform pg_temp.verifie('4c deux quittances COT pour le membre',
    (select count(*) from public.quittances q
       join public.paiements p on p.id = q.paiement_id
      where p.profil_id = u1 and q.type = 'cotisation') = 2);

  -- ===== 5 : INSCRIPTION (premier mois couvert) =====
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation)
  values ('inscription', 2000, u2, 'SIM-INS-1', true);
  update public.paiements set statut = 'confirme' where reference_fedapay = 'SIM-INS-1';

  perform pg_temp.verifie('5a inscription : un seul mois couvert, le mois courant',
    (select array_agg(mois) from public.cotisations where profil_id = u2) = array[m0]);

  -- ===== 6 : nb_mois EST IMMUABLE =====
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay, mode_simulation, nb_mois)
  values ('cotisation', 500, u2, 'SIM-COT-3', true, 1)
  returning id into pid3;

  select * into e from pg_temp.essai(null, 'postgres',
    format('update public.paiements set nb_mois = 2 where id = %L', pid3));
  perform pg_temp.verifie('6a changer nb_mois d''un paiement en attente est refuse',
    e.etat = '23514' and e.msg like '%immuables%');

  -- ===== 7 : GARDE DE LA TABLE cotisations =====
  select * into e from pg_temp.essai(null, 'postgres',
    format('update public.cotisations set mois = mois where profil_id = %L', u1));
  perform pg_temp.verifie('7a modification d''une cotisation refusee',
    e.etat = '23514' and e.msg like '%ne se modifie pas%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('delete from public.cotisations where profil_id = %L', u1));
  perform pg_temp.verifie('7b suppression d''une cotisation refusee',
    e.etat = '23514' and e.msg like '%ne se modifie pas%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.cotisations (profil_id, mois, paiement_id) values (%L, %L, %L)', u2, '2030-01-01', pid3));
  perform pg_temp.verifie('7c paiement non confirme : cotisation refusee',
    e.etat = '23514' and e.msg like '%exige un paiement%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.cotisations (profil_id, mois, paiement_id) values (%L, %L, %L)', u2, '2030-02-01', pid1));
  perform pg_temp.verifie('7d paiement d''un autre membre : cotisation refusee',
    e.etat = '23514' and e.msg like '%appartient pas%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.cotisations (profil_id, mois, paiement_id) values (%L, %L, %L)', u1, '2030-01-15', pid1));
  perform pg_temp.verifie('7e mois qui ne commence pas le 1er refuse',
    e.etat = '23514' and e.msg like '%cotisations_mois_debut_de_mois%');

  select * into e from pg_temp.essai(null, 'postgres',
    format('insert into public.cotisations (profil_id, mois, paiement_id) values (%L, %L, %L)', u1, m0, pid1));
  perform pg_temp.verifie('7f mois deja couvert : doublon refuse',
    e.etat = '23505' and e.msg like '%cotisations_un_par_mois%');

  -- ===== 8 : PARAMETRES =====
  perform pg_temp.verifie('8a parametres de cotisation presents avec les bonnes valeurs',
    (select count(*) from public.parametres
      where (cle, valeur) in (
        ('cotisation_mensuelle_fcfa', '500'::jsonb),
        ('mois_avance_max', '12'::jsonb),
        ('seuil_retard_mois', '2'::jsonb),
        ('seuil_retard_prolonge_mois', '6'::jsonb),
        ('perte_membre_actif_mois', '12'::jsonb),
        ('delai_renouvellement_jours', '30'::jsonb))) = 6);
  perform pg_temp.verifie('8b seuils et perte de qualite non publics',
    (select count(*) from public.parametres
      where cle in ('seuil_retard_mois', 'seuil_retard_prolonge_mois', 'perte_membre_actif_mois')
        and publique = false) = 3);
end;
$$;

rollback;
