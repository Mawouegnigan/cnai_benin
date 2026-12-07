-- Test de la migration 6 : paiements et lien adhesions.paiement_id.
-- Tout est annule a la fin (rollback).
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1', 'e1@test.local'),
  ('00000000-0000-0000-0000-0000000000e2', 'e2@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select v.id::uuid, 'Test', v.prenom, v.email, v.tel, d.id, c.id
from (values
  ('00000000-0000-0000-0000-0000000000e1', 'Un',   'e1@test.local', '0100000021'),
  ('00000000-0000-0000-0000-0000000000e2', 'Deux', 'e2@test.local', '0100000022')
) as v(id, prenom, email, tel)
join public.departements d on d.code = 'ATL'
join public.communes c on c.departement_id = d.id and c.nom = 'Abomey-Calavi';

do $$
declare
  p1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  p2 constant uuid := '00000000-0000-0000-0000-0000000000e2';
  v_don uuid;
  v_ins uuid;
  v_ren uuid;
  v_autre uuid;
  v_p2 uuid;
  v_attente uuid;
  v_adh uuid;
  n integer;
begin
  -- 1. don anonyme accepte
  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email)
  values ('don', 500, 'Donateur Anonyme', 'don@test.local')
  returning id into v_don;
  if (select profil_id from public.paiements where id = v_don) is not null then
    raise exception 'ECHEC : le don anonyme ne devrait pas avoir de profil';
  end if;
  raise notice 'OK 1 : don anonyme accepte';

  -- 2. inscription sans membre refusee
  begin
    insert into public.paiements (type, montant_fcfa) values ('inscription', 2000);
    raise exception 'ECHEC : inscription sans membre acceptee';
  exception when check_violation then
    raise notice 'OK 2 : inscription sans membre refusee';
  end;

  -- 3. identite de donateur refusee quand le membre est connu
  begin
    insert into public.paiements (type, montant_fcfa, profil_id, donateur_nom)
    values ('don', 500, p1, 'Quelqu un');
    raise exception 'ECHEC : identite de donateur acceptee avec un membre';
  exception when check_violation then
    raise notice 'OK 3 : identite de donateur reservee aux dons sans compte';
  end;

  -- 4. montant nul refuse
  begin
    insert into public.paiements (type, montant_fcfa) values ('don', 0);
    raise exception 'ECHEC : montant nul accepte';
  exception when check_violation then
    raise notice 'OK 4 : montant strictement positif';
  end;

  -- 5. un paiement ne peut pas etre cree deja confirme
  begin
    insert into public.paiements (type, montant_fcfa, statut, confirme_le, reference_fedapay)
    values ('don', 500, 'confirme', now(), 'SIM-DIRECT');
    raise exception 'ECHEC : paiement cree directement confirme';
  exception when check_violation then
    raise notice 'OK 5 : un paiement nait toujours en attente';
  end;

  -- 6. reference unique (idempotence)
  insert into public.paiements (type, montant_fcfa, reference_fedapay)
  values ('don', 500, 'SIM-U1');
  begin
    insert into public.paiements (type, montant_fcfa, reference_fedapay)
    values ('don', 700, 'SIM-U1');
    raise exception 'ECHEC : reference en double acceptee';
  exception when unique_violation then
    raise notice 'OK 6 : reference unique';
  end;

  -- 7. confirmation : confirme_le fixe par la base, jamais saisi
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p1, 'SIM-INS-1')
  returning id into v_ins;
  update public.paiements
     set statut = 'confirme', confirme_le = timestamptz '2000-01-01 00:00:00+00'
   where id = v_ins;
  if (select confirme_le from public.paiements where id = v_ins) is distinct from now() then
    raise exception 'ECHEC : confirme_le devrait etre fixe par la base';
  end if;
  raise notice 'OK 7 : confirmation, date fixee par la base';

  -- 8. confirmation sans reference refusee
  begin
    insert into public.paiements (type, montant_fcfa) values ('don', 500) returning id into v_attente;
    update public.paiements set statut = 'confirme' where id = v_attente;
    raise exception 'ECHEC : confirmation sans reference acceptee';
  exception when check_violation then
    raise notice 'OK 8 : confirmation impossible sans reference';
  end;

  -- 9. paiement confirme fige : modification, changement de statut, suppression
  begin
    update public.paiements set montant_fcfa = 1 where id = v_ins;
    raise exception 'ECHEC : montant d un paiement confirme modifie';
  exception when check_violation then
    raise notice 'OK 9a : paiement confirme non modifiable';
  end;
  begin
    update public.paiements set statut = 'annule', confirme_le = null where id = v_ins;
    raise exception 'ECHEC : paiement confirme annule';
  exception when check_violation then
    raise notice 'OK 9b : paiement confirme non annulable';
  end;
  begin
    delete from public.paiements where id = v_ins;
    raise exception 'ECHEC : paiement confirme supprime';
  exception when check_violation then
    raise notice 'OK 9c : paiement confirme non supprimable';
  end;

  -- 10. champs immuables et reference posee une seule fois
  insert into public.paiements (type, montant_fcfa, profil_id)
  values ('renouvellement', 2000, p1)
  returning id into v_ren;
  begin
    update public.paiements set montant_fcfa = 1 where id = v_ren;
    raise exception 'ECHEC : montant modifie en attente';
  exception when check_violation then
    raise notice 'OK 10a : montant immuable';
  end;
  begin
    update public.paiements set type = 'don' where id = v_ren;
    raise exception 'ECHEC : type modifie';
  exception when check_violation then
    raise notice 'OK 10b : type immuable';
  end;
  begin
    update public.paiements set profil_id = p2 where id = v_ren;
    raise exception 'ECHEC : payeur modifie';
  exception when check_violation then
    raise notice 'OK 10c : payeur immuable';
  end;
  update public.paiements set reference_fedapay = 'SIM-R1' where id = v_ren;
  begin
    update public.paiements set reference_fedapay = 'SIM-R2' where id = v_ren;
    raise exception 'ECHEC : reference modifiee';
  exception when check_violation then
    raise notice 'OK 10d : reference posee une seule fois';
  end;

  -- 11. idempotence du webhook : le second appel ne touche aucune ligne
  update public.paiements set statut = 'confirme'
   where reference_fedapay = 'SIM-R1' and statut = 'en_attente';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'ECHEC : le premier appel devrait confirmer 1 ligne (obtenu %)', n;
  end if;
  update public.paiements set statut = 'confirme'
   where reference_fedapay = 'SIM-R1' and statut = 'en_attente';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'ECHEC : le second appel devrait toucher 0 ligne (obtenu %)', n;
  end if;
  raise notice 'OK 11 : webhook idempotent';

  -- 12. echoue / annule : etats finaux
  insert into public.paiements (type, montant_fcfa) values ('don', 500) returning id into v_attente;
  update public.paiements set statut = 'echoue' where id = v_attente;
  begin
    update public.paiements set statut = 'en_attente' where id = v_attente;
    raise exception 'ECHEC : paiement echoue rouvert';
  exception when check_violation then
    raise notice 'OK 12 : echoue est un etat final';
  end;

  -- 13. lien adhesions.paiement_id
  -- 13a. paiement confirme, meme membre, meme type : accepte
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
  values (p1, 'inscription', date '2027-01-10', date '2027-01-11', 2000, v_ins)
  returning id into v_adh;
  raise notice 'OK 13a : adhesion liee a un paiement confirme';

  -- 13b. un paiement ne finance qu'une adhesion
  begin
    insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
    values (p1, 'inscription', date '2028-03-01', date '2028-03-02', 2000, v_ins);
    raise exception 'ECHEC : paiement utilise deux fois';
  exception when unique_violation then
    raise notice 'OK 13b : un paiement ne finance qu une adhesion';
  end;

  -- 13c. paiement non confirme refuse
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p1, 'SIM-PEND')
  returning id into v_attente;
  begin
    insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
    values (p1, 'inscription', date '2029-01-10', date '2029-01-11', 2000, v_attente);
    raise exception 'ECHEC : paiement en attente accepte';
  exception when check_violation then
    raise notice 'OK 13c : paiement non confirme refuse';
  end;
    update public.paiements set statut = 'echoue' where id = v_attente;

  -- 13d. paiement d'un autre membre refuse
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p2, 'SIM-INS-P2')
  returning id into v_p2;
  update public.paiements set statut = 'confirme' where id = v_p2;
  begin
    insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
    values (p1, 'inscription', date '2030-01-10', date '2030-01-11', 2000, v_p2);
    raise exception 'ECHEC : paiement d un autre membre accepte';
  exception when check_violation then
    raise notice 'OK 13d : paiement d un autre membre refuse';
  end;

  -- 13e. type incoherent refuse (paiement d'inscription pour un renouvellement)
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p1, 'SIM-INS-2')
  returning id into v_autre;
  update public.paiements set statut = 'confirme' where id = v_autre;
  begin
    insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
    values (p1, 'renouvellement', date '2031-01-10', date '2031-01-11', 2000, v_autre);
    raise exception 'ECHEC : type incoherent accepte';
  exception when check_violation then
    raise notice 'OK 13e : type du paiement et de l adhesion coherents';
  end;

  -- 13f. renouvellement avec son paiement de renouvellement : accepte
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa, paiement_id)
  values (p1, 'renouvellement', date '2028-01-10', date '2028-01-11', 2000, v_ren);
  raise notice 'OK 13f : renouvellement lie a son paiement';

  -- 13g. le lien ne change plus
  begin
    update public.adhesions set paiement_id = null where id = v_adh;
    raise exception 'ECHEC : lien supprime';
  exception when check_violation then
    raise notice 'OK 13g : lien retire impossible';
  end;
  begin
    update public.adhesions set paiement_id = v_autre where id = v_adh;
    raise exception 'ECHEC : lien change';
  exception when check_violation then
    raise notice 'OK 13h : lien modifie impossible';
  end;

  -- 13i. une adhesion sans paiement reste possible
  insert into public.adhesions (profil_id, type, date_debut, date_fin, montant_fcfa)
  values (p2, 'inscription', date '2027-02-01', date '2027-02-02', 0);
  raise notice 'OK 13i : adhesion sans paiement acceptee';

  -- 14. aucun droit direct pour anon et authenticated
  if has_table_privilege('anon', 'public.paiements', 'select')
     or has_table_privilege('authenticated', 'public.paiements', 'delete')
     or has_table_privilege('authenticated', 'public.paiements', 'insert')
     or has_table_privilege('authenticated', 'public.paiements', 'update') then
    raise exception 'ECHEC : paiements accessible a l API';
  end if;
  raise notice 'OK 14 : paiements fermee a l API';
end $$;

rollback;