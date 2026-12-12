-- Test de la migration 21 : validation d'une inscription et creation de l'adhesion.
-- Tout est annule a la fin (rollback). Les droits et policies reels sont utilises
-- (lots RLS en place) : aucun droit temporaire n'est cree.
--
-- Identifiants de test :
--   n1 = admin national (President national)      d1 = admin departement ATL (President ATL)
--   m1 = membre ATL en attente, paiement confirme  m2 = membre ATL en attente, sans paiement
--   m3 = membre ATL en attente, paiement en attente m4 = membre ZOU en attente, paiement confirme
--   m5 = membre ATL en attente, paiement confirme  m6 = membre ATL en attente, valide par le proprietaire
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
  ('00000000-0000-0000-0000-000000000301', 'vn1@test.local'),
  ('00000000-0000-0000-0000-000000000302', 'vd1@test.local'),
  ('00000000-0000-0000-0000-000000000311', 'vm1@test.local'),
  ('00000000-0000-0000-0000-000000000312', 'vm2@test.local'),
  ('00000000-0000-0000-0000-000000000313', 'vm3@test.local'),
  ('00000000-0000-0000-0000-000000000314', 'vm4@test.local'),
  ('00000000-0000-0000-0000-000000000315', 'vm5@test.local'),
  ('00000000-0000-0000-0000-000000000316', 'vm6@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select v.id::uuid, 'Valid', v.prenom, v.email, v.tel, d.id, c.id
from (values
  ('00000000-0000-0000-0000-000000000301', 'NatUn',  'vn1@test.local', '0100000301', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-000000000302', 'DepUn',  'vd1@test.local', '0100000302', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-000000000311', 'MemUn',  'vm1@test.local', '0100000311', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-000000000312', 'MemDeux', 'vm2@test.local', '0100000312', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-000000000313', 'MemTrois', 'vm3@test.local', '0100000313', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-000000000314', 'MemQuatre', 'vm4@test.local', '0100000314', 'ZOU', 'Bohicon'),
  ('00000000-0000-0000-0000-000000000315', 'MemCinq', 'vm5@test.local', '0100000315', 'ATL', 'Abomey-Calavi'),
  ('00000000-0000-0000-0000-000000000316', 'MemSix',  'vm6@test.local', '0100000316', 'ATL', 'Abomey-Calavi')
) as v(id, prenom, email, tel, dept, commune)
join public.departements d on d.code = v.dept
join public.communes c on c.departement_id = d.id and c.nom = v.commune;

-- n1 et d1 valides par le proprietaire, puis mandats de President (national et ATL)
update public.profils set statut = 'valide'
 where email in ('vn1@test.local', 'vd1@test.local');

do $$
declare
  v_atl smallint := (select id from public.departements where code = 'ATL');
  v_pres smallint := (select id from public.postes where ordre = 1);
begin
  insert into public.mandats_bureau (profil_id, poste_id, niveau)
  values ('00000000-0000-0000-0000-000000000301', v_pres, 'national');
  insert into public.mandats_bureau (profil_id, poste_id, niveau, departement_id)
  values ('00000000-0000-0000-0000-000000000302', v_pres, 'departemental', v_atl);
end;
$$;

-- Paiements d'inscription : confirmes pour m1, m4, m5 ; en attente pour m3 ; aucun pour m2 et m6
insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
select 'inscription',
       (select (p.valeur #>> '{}')::integer from public.parametres p where p.cle = 'montant_inscription_fcfa'),
       v.id::uuid, v.ref
from (values
  ('00000000-0000-0000-0000-000000000311', 'SIM-VAL-M1'),
  ('00000000-0000-0000-0000-000000000313', 'SIM-VAL-M3'),
  ('00000000-0000-0000-0000-000000000314', 'SIM-VAL-M4'),
  ('00000000-0000-0000-0000-000000000315', 'SIM-VAL-M5')
) as v(id, ref);

update public.paiements set statut = 'confirme'
 where reference_fedapay in ('SIM-VAL-M1', 'SIM-VAL-M4', 'SIM-VAL-M5');

do $$
begin
  perform pg_temp.verifier(
    (select role from public.profils where id = '00000000-0000-0000-0000-000000000301') = 'admin_national',
    '0a fixture : n1 est admin_national');
  perform pg_temp.verifier(
    (select role from public.profils where id = '00000000-0000-0000-0000-000000000302') = 'admin_departement',
    '0b fixture : d1 est admin_departement');
end;
$$;

-- ---------------------------------------------------------------------------
-- 1. Validation par l'admin national d'un membre ayant paye
-- ---------------------------------------------------------------------------
do $$
declare
  c_n1 constant uuid := '00000000-0000-0000-0000-000000000301';
  c_m1 constant uuid := '00000000-0000-0000-0000-000000000311';
  v_duree integer := (select (p.valeur #>> '{}')::integer from public.parametres p
                       where p.cle = 'duree_adhesion_mois');
begin
  perform pg_temp.essayer(c_n1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_m1),
    'aucune', '1a l''admin national valide un membre ayant paye');
  perform pg_temp.verifier(exists (
    select 1 from public.profils
     where id = c_m1 and statut = 'valide' and matricule is not null and valide_par = c_n1),
    '1b statut, matricule et valide_par renseignes');
  perform pg_temp.verifier(exists (
    select 1
    from public.adhesions a
    join public.profils p on p.id = a.profil_id
    join public.paiements pa on pa.id = a.paiement_id
    where a.profil_id = c_m1
      and a.type = 'inscription'
      and pa.reference_fedapay = 'SIM-VAL-M1'
      and a.montant_fcfa = pa.montant_fcfa
      and a.date_debut = (p.valide_le at time zone 'Africa/Porto-Novo')::date
      and a.date_fin = (a.date_debut + make_interval(months => v_duree))::date),
    '1c adhesion creee, reliee au paiement, dates et montant corrects');
  perform pg_temp.verifier(
    (select count(*) from public.adhesions where profil_id = c_m1) = 1,
    '1d une seule adhesion pour m1');
end;
$$;

-- ---------------------------------------------------------------------------
-- 2 et 3. Sans paiement confirme : validation refusee, aucun matricule consomme
-- ---------------------------------------------------------------------------
do $$
declare
  c_n1 constant uuid := '00000000-0000-0000-0000-000000000301';
  c_m2 constant uuid := '00000000-0000-0000-0000-000000000312';
  c_m3 constant uuid := '00000000-0000-0000-0000-000000000313';
  v_compteur integer := (select dernier_numero from public.compteurs_matricule where id = 1);
begin
  perform pg_temp.essayer(c_n1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_m2),
    '23514', '2a validation refusee sans aucun paiement');
  perform pg_temp.essayer(c_n1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_m3),
    '23514', '3a validation refusee avec un paiement seulement en attente');
  perform pg_temp.verifier(
    (select count(*) from public.profils
      where id in (c_m2, c_m3) and statut = 'en_attente' and matricule is null) = 2,
    '3b m2 et m3 restent en attente, sans matricule');
  perform pg_temp.verifier(
    (select dernier_numero from public.compteurs_matricule where id = 1) = v_compteur,
    '3c aucun numero de matricule consomme');
  perform pg_temp.verifier(
    not exists (select 1 from public.adhesions where profil_id in (c_m2, c_m3)),
    '3d aucune adhesion creee');
end;
$$;

-- ---------------------------------------------------------------------------
-- 4 et 5. Admin de departement : ne decide jamais d'une inscription (migration 22)
--         L'admin national valide ensuite m5 comme avant
-- ---------------------------------------------------------------------------
do $$
declare
  c_n1 constant uuid := '00000000-0000-0000-0000-000000000301';
  c_d1 constant uuid := '00000000-0000-0000-0000-000000000302';
  c_m3 constant uuid := '00000000-0000-0000-0000-000000000313';
  c_m4 constant uuid := '00000000-0000-0000-0000-000000000314';
  c_m5 constant uuid := '00000000-0000-0000-0000-000000000315';
begin
  -- La RLS masque le profil ZOU : aucune ligne touchee, la garde ne se declenche pas
  perform pg_temp.essayer(c_d1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_m4),
    'aucune', '4a l''admin ATL ne voit pas le membre ZOU');
  perform pg_temp.verifier(
    (select statut from public.profils where id = c_m4) = 'en_attente'
    and not exists (select 1 from public.adhesions where profil_id = c_m4),
    '4b le membre ZOU reste en attente, sans adhesion');

  -- Dans son perimetre, l'admin de departement est refuse (m5 a pourtant paye)
  perform pg_temp.essayer(c_d1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_m5),
    '42501', '5a l''admin ATL ne peut pas valider un membre de son departement');
  perform pg_temp.verifier(
    (select statut = 'en_attente' and matricule is null from public.profils where id = c_m5)
    and not exists (select 1 from public.adhesions where profil_id = c_m5),
    '5b m5 reste en attente, sans matricule ni adhesion');

  -- Le rejet avec motif est refuse de la meme facon
  perform pg_temp.essayer(c_d1,
    format($q$update public.profils set statut = 'rejete', motif_rejet = 'Refus de test' where id = %L$q$, c_m3),
    '42501', '5c l''admin ATL ne peut pas rejeter un membre de son departement');
  perform pg_temp.verifier(
    (select statut = 'en_attente' and motif_rejet is null from public.profils where id = c_m3),
    '5d m3 reste en attente, sans motif de rejet');

  -- L'admin national valide m5 : adhesion creee, valide_par = n1
  perform pg_temp.essayer(c_n1,
    format($q$update public.profils set statut = 'valide' where id = %L$q$, c_m5),
    'aucune', '5e l''admin national valide m5');
  perform pg_temp.verifier(
    (select count(*) from public.adhesions where profil_id = c_m5 and type = 'inscription') = 1
    and (select valide_par from public.profils where id = c_m5) = c_n1,
    '5f adhesion creee pour m5, valide_par = admin national');
end;
$$;

-- ---------------------------------------------------------------------------
-- 6 et 7. Rejet sans paiement possible ; validation par le proprietaire sans adhesion
-- ---------------------------------------------------------------------------
do $$
declare
  c_n1 constant uuid := '00000000-0000-0000-0000-000000000301';
  c_m2 constant uuid := '00000000-0000-0000-0000-000000000312';
  c_m6 constant uuid := '00000000-0000-0000-0000-000000000316';
begin
  perform pg_temp.essayer(c_n1,
    format($q$update public.profils set statut = 'rejete', motif_rejet = 'Dossier incomplet' where id = %L$q$, c_m2),
    'aucune', '6a rejet avec motif accepte, meme sans paiement');

  update public.profils set statut = 'valide' where id = c_m6;
  perform pg_temp.verifier(
    (select statut = 'valide' and matricule is not null from public.profils where id = c_m6)
    and not exists (select 1 from public.adhesions where profil_id = c_m6),
    '7a le proprietaire valide sans paiement, sans adhesion');
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Fonction paiement_inscription_confirme : droits et resultat
-- ---------------------------------------------------------------------------
do $$
declare
  c_n1 constant uuid := '00000000-0000-0000-0000-000000000301';
  c_m1 constant uuid := '00000000-0000-0000-0000-000000000311';
  c_m3 constant uuid := '00000000-0000-0000-0000-000000000313';
begin
  perform pg_temp.essayer(c_m3,
    format($q$select public.paiement_inscription_confirme(%L)$q$, c_m1),
    '42501', '8a un membre ne peut pas interroger le profil d''un autre');
  perform pg_temp.essayer(c_m3,
    format($q$select public.paiement_inscription_confirme(%L)$q$, c_m3),
    'aucune', '8b un membre interroge son propre profil');
  -- Division par zero si la fonction repond vrai : le paiement de m1 est deja rattache
  perform pg_temp.essayer(c_n1,
    format($q$select 1 / (case when public.paiement_inscription_confirme(%L) then 0 else 1 end)$q$, c_m1),
    'aucune', '8c un paiement deja rattache n''est plus disponible');
  perform pg_temp.verifier(
    not has_function_privilege('anon', 'public.paiement_inscription_confirme(uuid)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.paiement_inscription_confirme(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.profils_exiger_paiement()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.profils_creer_adhesion()', 'EXECUTE'),
    '8d droits d''execution des fonctions');
end;
$$;

select 'OK : tous les tests de la migration 21 sont passes' as resultat;
rollback;