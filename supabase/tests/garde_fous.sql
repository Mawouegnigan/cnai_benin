-- Test de la migration 4 : garde-fous sur profils et journal_admin.
-- Tout est annule a la fin (rollback).
--
-- Les acteurs API sont simules avec le role authenticated et un JWT factice.
-- La migration RLS n'existe pas encore : des droits et policies TEMPORAIRES sont crees
-- dans la transaction pour que les gardes soient atteints. Ils disparaissent au rollback.
--
-- Identifiants de test :
--   e1 = admin national (President national)      e2 = admin departement ATL (President ATL)
--   e3 = membre ATL en attente                    e4 = membre ZOU en attente
--   e5 = membre ATL valide                        e6 = membre ATL en attente (test departement)
--   e7, e8 = utilisateurs auth sans profil        e9 = membre ATL en attente (test rejet)
--   ea = membre ATL en attente (valide par e2)
\set ON_ERROR_STOP on
begin;

-- ---------------------------------------------------------------------------
-- Fonctions d'aide (temporaires)
-- ---------------------------------------------------------------------------
create function pg_temp.verifier(p_condition boolean, p_label text)
returns void
language plpgsql
as $$
begin
  if p_condition is not true then
    raise exception 'ECHEC %', p_label;
  end if;
  raise notice 'OK %', p_label;
end;
$$;

-- Execute p_sql en tant qu'utilisateur API p_acteur et compare le SQLSTATE obtenu
-- ('aucune' = pas d'erreur) a celui attendu.
create function pg_temp.essayer(p_acteur uuid, p_sql text, p_attendu text, p_label text)
returns void
language plpgsql
as $$
declare
  v_obtenu text;
  v_msg text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_acteur, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_acteur::text, ''), true);
  set local role authenticated;
  begin
    execute p_sql;
    v_obtenu := 'aucune';
  exception when others then
    v_obtenu := sqlstate;
    v_msg := sqlerrm;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if v_obtenu is distinct from p_attendu then
    raise exception 'ECHEC % : attendu %, obtenu % (%)',
      p_label, p_attendu, v_obtenu, coalesce(v_msg, 'pas d''erreur');
  end if;
  raise notice 'OK %', p_label;
end;
$$;

-- ---------------------------------------------------------------------------
-- Fixtures (executees par le proprietaire : les gardes ne bloquent pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1', 'gn1@test.local'),
  ('00000000-0000-0000-0000-0000000000e2', 'gd1@test.local'),
  ('00000000-0000-0000-0000-0000000000e3', 'gm1@test.local'),
  ('00000000-0000-0000-0000-0000000000e4', 'gm2@test.local'),
  ('00000000-0000-0000-0000-0000000000e5', 'gm3@test.local'),
  ('00000000-0000-0000-0000-0000000000e6', 'gm4@test.local'),
  ('00000000-0000-0000-0000-0000000000e7', 'gi1@test.local'),
  ('00000000-0000-0000-0000-0000000000e8', 'gi2@test.local'),
  ('00000000-0000-0000-0000-0000000000e9', 'gm5@test.local'),
  ('00000000-0000-0000-0000-0000000000ea', 'gm6@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select v.id::uuid, 'Garde', v.prenom, v.email, v.tel, d.id, c.id
from (values
  ('00000000-0000-0000-0000-0000000000e1', 'NatUn',        'gn1@test.local', '0100000101', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000e2', 'DepUn',        'gd1@test.local', '0100000102', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000e3', 'MembreUn',     'gm1@test.local', '0100000103', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000e4', 'MembreDeux',   'gm2@test.local', '0100000104', 'ZOU', 'Bohicon'),
  ('00000000-0000-0000-0000-0000000000e5', 'MembreTrois',  'gm3@test.local', '0100000105', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000e6', 'MembreQuatre', 'gm4@test.local', '0100000106', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000e9', 'MembreCinq',   'gm5@test.local', '0100000109', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-0000000000ea', 'MembreSix',    'gm6@test.local', '0100000110', 'ATL', 'Abomey-Calavi')
) as v(id, prenom, email, tel, dept, commune)
join public.departements d on d.code = v.dept
join public.communes c on c.departement_id = d.id and c.nom = v.commune;

-- e1, e2, e5 valides par le proprietaire (le trigger matricule attribue le matricule)
update public.profils set statut = 'valide'
 where email in ('gn1@test.local', 'gd1@test.local', 'gm3@test.local');

-- Mandats : e1 President national, e2 President departemental ATL
do $$
declare
  v_atl smallint := (select id from public.departements where code = 'ATL');
  v_pres smallint := (select id from public.postes where ordre = 1);
begin
  insert into public.mandats_bureau (profil_id, poste_id, niveau)
  values ('00000000-0000-0000-0000-0000000000e1', v_pres, 'national');
  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
  values ('00000000-0000-0000-0000-0000000000e2', v_pres, 'departemental', v_atl);
end;
$$;

-- Paiements d'inscription confirmes pour e3 et ea : depuis la migration 21,
-- une validation par l'API exige un paiement d'inscription confirme (tests 5a et 5e).
-- Parcours reel : creation en attente, puis confirmation (la garde pose confirme_le).
insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
select 'inscription',
       (select (p.valeur #>> '{}')::integer from public.parametres p where p.cle = 'montant_inscription_fcfa'),
       v.id::uuid, v.ref
from (values
  ('00000000-0000-0000-0000-0000000000e3', 'SIM-TEST-E3'),
  ('00000000-0000-0000-0000-0000000000ea', 'SIM-TEST-EA')
) as v(id, ref);

update public.paiements set statut = 'confirme'
 where reference_fedapay in ('SIM-TEST-E3', 'SIM-TEST-EA');

-- Droits et policies TEMPORAIRES sur profils (annules au rollback)
grant select, insert, update on public.profils to authenticated;
create policy garde_test_profils on public.profils
  for all to authenticated using (true) with check (true);

do $$
begin
  perform pg_temp.verifier(
    (select role from public.profils where id = '00000000-0000-0000-0000-0000000000e1') = 'admin_national',
    '0a fixture : e1 est admin_national');
  perform pg_temp.verifier(
    (select role from public.profils where id = '00000000-0000-0000-0000-0000000000e2') = 'admin_departement',
    '0b fixture : e2 est admin_departement');
end;
$$;

-- ---------------------------------------------------------------------------
-- 1 et 2. Garde a l'insertion
-- ---------------------------------------------------------------------------
do $$
declare
  c_e1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  c_e7 constant uuid := '00000000-0000-0000-0000-0000000000e7';
  c_e8 constant uuid := '00000000-0000-0000-0000-0000000000e8';
  v_atl smallint := (select id from public.departements where code = 'ATL');
  v_com smallint := (select id from public.communes where departement_id = v_atl and nom = 'Abomey-Calavi');
begin
  -- 1. Insertion API avec des valeurs forgees : acceptee, mais ramenee aux valeurs par defaut
  perform pg_temp.essayer(c_e7,
    format($q$insert into public.profils
        (id, nom, prenom, email, telephone, departement_id, commune_id,
         statut, role, matricule, valide_le, valide_par, notes_admin)
      values (%L, 'Garde', 'Insert', 'gi1@test.local', '0100000107', %s, %s,
         'valide', 'admin_national', 'CNAI-ATL-9999', now(), %L, 'triche')$q$,
      c_e7, v_atl, v_com, c_e1),
    'aucune', '1a insertion API de son propre profil acceptee');
  perform pg_temp.verifier(exists (
    select 1 from public.profils
     where id = c_e7
       and statut = 'en_attente' and role = 'membre'
       and matricule is null and valide_le is null and valide_par is null
       and notes_admin is null and perimetre_departement_id is null),
    '1b valeurs forgees ramenees aux valeurs par defaut');

  -- 2. Insertion d'un profil pour un autre utilisateur : refusee
  perform pg_temp.essayer(c_e7,
    format($q$insert into public.profils
        (id, nom, prenom, email, telephone, departement_id, commune_id)
      values (%L, 'Garde', 'Autre', 'gi2@test.local', '0100000108', %s, %s)$q$,
      c_e8, v_atl, v_com),
    '42501', '2a profil pour un autre utilisateur refuse');
  perform pg_temp.verifier(
    not exists (select 1 from public.profils where id = c_e8),
    '2b aucune ligne creee pour l''autre utilisateur');

  -- 2c. Sans JWT : refuse
  perform pg_temp.essayer(null,
    format($q$insert into public.profils
        (id, nom, prenom, email, telephone, departement_id, commune_id)
      values (%L, 'Garde', 'Anonyme', 'gi2@test.local', '0100000108', %s, %s)$q$,
      c_e8, v_atl, v_com),
    '42501', '2c insertion sans utilisateur connecte refusee');
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Champs reserves : un membre ne peut pas les modifier
-- ---------------------------------------------------------------------------
do $$
declare
  c_e1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  c_e3 constant uuid := '00000000-0000-0000-0000-0000000000e3';
  c_e4 constant uuid := '00000000-0000-0000-0000-0000000000e4';
  v_atl smallint := (select id from public.departements where code = 'ATL');
begin
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set role = 'admin_national' where id = %L$q$, c_e3),
    '42501', '3a un membre ne peut pas changer son role');
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e3),
    '42501', '3b un membre ne peut pas changer son statut');
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set matricule = 'CNAI-ATL-0042' where id = %L$q$, c_e3),
    '42501', '3c un membre ne peut pas fixer son matricule');
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set valide_par = %L where id = %L$q$, c_e1, c_e3),
    '42501', '3d un membre ne peut pas fixer valide_par');
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set perimetre_departement_id = %s where id = %L$q$, v_atl, c_e3),
    '42501', '3e un membre ne peut pas fixer son perimetre');
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set notes_admin = 'x' where id = %L$q$, c_e3),
    '42501', '3f un membre ne peut pas ecrire notes_admin sur son profil');

  -- Il peut en revanche modifier ses informations ordinaires
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set profession = 'Enseignant' where id = %L$q$, c_e3),
    'aucune', '3g un membre modifie sa profession');
  perform pg_temp.verifier(
    (select profession from public.profils where id = c_e3) = 'Enseignant',
    '3h la profession a bien ete modifiee');

  -- Mais pas le profil d'un autre membre
  perform pg_temp.essayer(c_e3,
    format($q$update public.profils set profession = 'Pirate' where id = %L$q$, c_e4),
    '42501', '3i un membre ne peut pas modifier le profil d''un autre');

  -- Meme un admin ne change pas le role directement
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set role = 'admin_national' where id = %L$q$, c_e3),
    '42501', '3j meme un admin ne change pas le role directement');
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Departement : modifiable avant le matricule, fige ensuite
-- ---------------------------------------------------------------------------
do $$
declare
  c_e5 constant uuid := '00000000-0000-0000-0000-0000000000e5';
  c_e6 constant uuid := '00000000-0000-0000-0000-0000000000e6';
  v_zou smallint := (select id from public.departements where code = 'ZOU');
  v_com_zou smallint := (select id from public.communes where departement_id = v_zou and nom = 'Bohicon');
begin
  perform pg_temp.essayer(c_e6,
    format($q$update public.profils set departement_id = %s, commune_id = %s where id = %L$q$,
      v_zou, v_com_zou, c_e6),
    'aucune', '4a departement modifiable avant le matricule');
  perform pg_temp.verifier(
    (select departement_id from public.profils where id = c_e6) = v_zou,
    '4b le departement a bien change');

  perform pg_temp.verifier(
    (select matricule from public.profils where id = c_e5) is not null,
    '4c fixture : e5 a un matricule');
  perform pg_temp.essayer(c_e5,
    format($q$update public.profils set departement_id = %s, commune_id = %s where id = %L$q$,
      v_zou, v_com_zou, c_e5),
    '23514', '4d departement fige apres attribution du matricule');
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Administrateurs : portee, transitions, journal
-- ---------------------------------------------------------------------------
do $$
declare
  c_e1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  c_e2 constant uuid := '00000000-0000-0000-0000-0000000000e2';
  c_e3 constant uuid := '00000000-0000-0000-0000-0000000000e3';
  c_e4 constant uuid := '00000000-0000-0000-0000-0000000000e4';
  c_e5 constant uuid := '00000000-0000-0000-0000-0000000000e5';
  c_e9 constant uuid := '00000000-0000-0000-0000-0000000000e9';
  c_ea constant uuid := '00000000-0000-0000-0000-0000000000ea';
begin
  -- 5a. L'admin national valide un membre
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e3),
    'aucune', '5a l''admin national valide un membre');
  perform pg_temp.verifier(exists (
    select 1 from public.profils
     where id = c_e3 and statut = 'valide' and matricule is not null
       and valide_le is not null and valide_par = c_e1),
    '5b matricule, date et valide_par renseignes');
  perform pg_temp.verifier((
    select count(*) from public.journal_admin
     where cible_profil_id = c_e3 and action = 'validation' and acteur_id = c_e1) = 1,
    '5c la validation ecrit une ligne dans journal_admin');

  -- 5d. Un admin ne se suspend pas lui-meme
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'suspendu' where id = %L$q$, c_e1),
    '42501', '5d un admin ne peut pas se suspendre lui-meme');

  -- 5e. L'admin de departement ne valide plus une inscription (migration 22)
  perform pg_temp.essayer(c_e2,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_ea),
    '42501', '5e l''admin de departement ne peut pas valider un membre de son departement');
  perform pg_temp.verifier(
    (select statut from public.profils where id = c_ea) = 'en_attente'
    and not exists (
      select 1 from public.journal_admin
       where cible_profil_id = c_ea and action = 'validation'),
    '5f ea reste en attente, aucune validation dans le journal');

  -- 5g. Hors de son departement : refuse
  perform pg_temp.essayer(c_e2,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e4),
    '42501', '5g l''admin de departement ne gere pas un autre departement');

  -- 5h. Un admin de departement ne gere pas un admin
  perform pg_temp.essayer(c_e2,
    format($q$update public.profils set statut = 'suspendu' where id = %L$q$, c_e1),
    '42501', '5h l''admin de departement ne gere pas un admin national');

  -- 5i. Rejet sans motif : refuse ; avec motif : accepte
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'rejete' where id = %L$q$, c_e9),
    '23514', '5i rejet sans motif refuse');
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'rejete', motif_rejet = 'Dossier incomplet' where id = %L$q$, c_e9),
    'aucune', '5j rejet avec motif accepte');
  perform pg_temp.verifier(exists (
    select 1 from public.journal_admin
     where cible_profil_id = c_e9 and action = 'rejet' and acteur_id = c_e1
       and details ->> 'motif_rejet' = 'Dossier incomplet'),
    '5k journal : rejet avec son motif');

  -- 5l. Transition interdite : rejete vers valide
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e9),
    '23514', '5l transition rejete vers valide refusee');

  -- 5m. Suspension puis reactivation d'un membre valide
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'suspendu', motif_suspension = 'Motif de test' where id = %L$q$, c_e5),
    'aucune', '5m suspension d''un membre valide');
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e5),
    'aucune', '5n reactivation du membre');
  perform pg_temp.verifier((
    select count(*) from public.journal_admin
     where cible_profil_id = c_e5 and acteur_id = c_e1 and action = 'suspension') = 1
    and (
    select count(*) from public.journal_admin
     where cible_profil_id = c_e5 and acteur_id = c_e1 and action = 'reactivation') = 1,
    '5o journal : une suspension et une reactivation');

  -- 5p. Suspension puis reactivation d'un admin de departement par l'API :
  --     la synchronisation du role (SECURITY DEFINER) ne doit pas etre bloquee par les gardes
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'suspendu', motif_suspension = 'Motif de test' where id = %L$q$, c_e2),
    'aucune', '5p suspension d''un admin de departement par l''admin national');
  raise notice 'INFO role de e2 pendant la suspension : %',
    (select role from public.profils where id = c_e2);
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e2),
    'aucune', '5q reactivation de l''admin de departement');
  raise notice 'INFO role de e2 apres reactivation : % (perimetre : %)',
    (select role from public.profils where id = c_e2),
    (select perimetre_departement_id from public.profils where id = c_e2);
      -- 5r a 5x. Motif de suspension (migration 32)
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'suspendu' where id = %L$q$, c_e5),
    '23514', '5r suspension sans motif refusee');
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'suspendu', motif_suspension = 'abc' where id = %L$q$, c_e5),
    '23514', '5s suspension avec motif trop court refusee');
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set motif_suspension = 'Autre motif' where id = %L$q$, c_e5),
    '42501', '5t motif non modifiable sans changement de statut');
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'suspendu', motif_suspension = 'Absences repetees' where id = %L$q$, c_e5),
    'aucune', '5u suspension avec motif');
  perform pg_temp.verifier(
    (select motif_suspension from public.profils where id = c_e5) = 'Absences repetees'
    and exists (
      select 1 from public.journal_admin
       where cible_profil_id = c_e5 and action = 'suspension'
         and details ->> 'motif_suspension' = 'Absences repetees'),
    '5v motif enregistre et copie dans le journal');
  perform pg_temp.essayer(c_e1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_e5),
    'aucune', '5w reactivation apres suspension motivee');
  perform pg_temp.verifier(
    (select motif_suspension from public.profils where id = c_e5) is null,
    '5x motif vide apres reactivation');
      perform pg_temp.essayer(c_e2,
    format($q$update public.profils set statut = 'suspendu', motif_suspension = 'Motif de test' where id = %L$q$, c_e5),
    '42501', '5y suspension par un admin de departement refusee');
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Journal : mandats et changements de role (actions du proprietaire : acteur NULL)
-- ---------------------------------------------------------------------------
do $$
declare
  c_e1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  c_e2 constant uuid := '00000000-0000-0000-0000-0000000000e2';
  c_e5 constant uuid := '00000000-0000-0000-0000-0000000000e5';
  v_atl smallint := (select id from public.departements where code = 'ATL');
  v_sg smallint := (select id from public.postes where ordre = 3);
begin
  -- Changements de role deduits des mandats de depart
  perform pg_temp.verifier(exists (
    select 1 from public.journal_admin
     where cible_profil_id = c_e1 and action = 'changement_role' and acteur_id is null
       and details ->> 'nouveau_role' = 'admin_national'),
    '6a journal : changement_role de e1 vers admin_national');
  perform pg_temp.verifier(exists (
    select 1 from public.journal_admin
     where cible_profil_id = c_e2 and action = 'changement_role' and acteur_id is null
       and details ->> 'ancien_role' = 'membre'
       and details ->> 'nouveau_role' = 'admin_departement'),
    '6b journal : changement_role de e2 vers admin_departement');

  -- Un mandat cree puis termine ecrit deux lignes
  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
  values (c_e5, v_sg, 'departemental', v_atl);
  perform pg_temp.verifier((
    select count(*) from public.journal_admin
     where cible_profil_id = c_e5 and action = 'mandat_cree') = 1,
    '6c journal : mandat_cree');

  update public.mandats_bureau set date_fin = current_date + 1 where profil_id = c_e5;
  perform pg_temp.verifier((
    select count(*) from public.journal_admin
     where cible_profil_id = c_e5 and action = 'mandat_termine') = 1,
    '6d journal : mandat_termine');
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Le journal est en lecture seule pour les roles API
-- ---------------------------------------------------------------------------
do $$
declare
  c_e1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
begin
    perform pg_temp.verifier(
    has_table_privilege('authenticated', 'public.journal_admin', 'SELECT')
    and not has_table_privilege('authenticated', 'public.journal_admin', 'INSERT,UPDATE,DELETE,TRUNCATE')
    and not has_table_privilege('anon', 'public.journal_admin', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),
    '7a anon sans droit, authenticated en lecture seule');
  perform pg_temp.essayer(c_e1,
    $q$insert into public.journal_admin (action) values ('validation')$q$,
    '42501', '7b insertion API refusee');
  if (select count(*) from public.journal_admin) = 0 then
    raise exception 'ECHEC 7c : journal vide, controle sans valeur';
  end if;
  perform pg_temp.essayer('00000000-0000-0000-0000-0000000000e3',
    $q$select 1 / (1 - least(count(*), 1)) from public.journal_admin$q$,
    'aucune', '7c un non-admin ne voit aucune ligne du journal');
end;
$$;

-- Droits et policy TEMPORAIRES pour atteindre le trigger d'immutabilite lui-meme
grant select, update, delete on public.journal_admin to authenticated;
create policy garde_test_journal on public.journal_admin
  for all to authenticated using (true) with check (true);

do $$
declare
  c_e1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  v_avant bigint := (select count(*) from public.journal_admin);
begin
  perform pg_temp.essayer(c_e1,
    $q$update public.journal_admin set details = '{}'::jsonb$q$,
    '42501', '7d le trigger refuse la modification du journal');
  perform pg_temp.essayer(c_e1,
    $q$delete from public.journal_admin$q$,
    '42501', '7e le trigger refuse la suppression du journal');
  perform pg_temp.verifier(
    (select count(*) from public.journal_admin) = v_avant
    and not exists (select 1 from public.journal_admin where details = '{}'::jsonb),
    '7f le journal est intact');
end;
$$;

select 'OK : tous les tests de la migration 4 sont passes' as resultat;
rollback;