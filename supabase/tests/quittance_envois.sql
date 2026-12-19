-- Test des migrations 34 et 35 : suivi des envois d'e-mail des quittances.
-- Tout est annule a la fin (rollback).
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1', 'e1@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select '00000000-0000-0000-0000-0000000000e1'::uuid, 'Test', 'Envoi', 'e1@test.local', '0100000041', d.id, c.id
from public.departements d
join public.communes c on c.departement_id = d.id and c.nom = 'Abomey-Calavi'
where d.code = 'ATL';

do $$
declare
  p1 constant uuid := '00000000-0000-0000-0000-0000000000e1';
  v_pay1 uuid;
  v_pay2 uuid;
  v_pay3 uuid;
  v_pay7 uuid;
  v_pay8 uuid;
  v_q1 uuid;
  v_q2 uuid;
  v_q3 uuid;
  v_envoi public.quittance_envois%rowtype;
  v_n integer;
  v_t integer;
  v_numero text;
  v_ok boolean;
begin
  -- 1. un paiement confirme cree une ligne de suivi
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p1, 'SIM-E1')
  returning id into v_pay1;
  update public.paiements set statut = 'confirme' where id = v_pay1;
  select id into v_q1 from public.quittances where paiement_id = v_pay1;

  insert into public.paiements (type, montant_fcfa, reference_fedapay)
  values ('don', 500, 'SIM-E2')
  returning id into v_pay2;
  update public.paiements set statut = 'confirme' where id = v_pay2;
  select id into v_q2 from public.quittances where paiement_id = v_pay2;

  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay)
  values ('don', 1000, 'Marie Donatrice', 'marie@test.local', 'SIM-E3')
  returning id into v_pay3;
  update public.paiements set statut = 'confirme' where id = v_pay3;
  select id into v_q3 from public.quittances where paiement_id = v_pay3;

  select * into v_envoi from public.quittance_envois where quittance_id = v_q1;
  if not found or v_envoi.statut <> 'en_attente' or v_envoi.tentatives <> 0 then
    raise exception 'ECHEC : membre avec e-mail, la ligne devrait etre en_attente';
  end if;
  select * into v_envoi from public.quittance_envois where quittance_id = v_q2;
  if not found or v_envoi.statut <> 'sans_email' then
    raise exception 'ECHEC : don sans e-mail, la ligne devrait etre sans_email';
  end if;
  select * into v_envoi from public.quittance_envois where quittance_id = v_q3;
  if not found or v_envoi.statut <> 'en_attente' then
    raise exception 'ECHEC : don avec e-mail, la ligne devrait etre en_attente';
  end if;
  raise notice 'OK 1 : ligne de suivi creee (en_attente / sans_email)';

  -- 2. une ligne sans_email n'est jamais reservee
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E2');
  if v_n <> 0 then
    raise exception 'ECHEC : une ligne sans_email a ete reservee';
  end if;
  if (select statut from public.quittance_envois where quittance_id = v_q2) <> 'sans_email' then
    raise exception 'ECHEC : le statut sans_email a change';
  end if;
  raise notice 'OK 2 : sans_email jamais reserve';

  -- 3. reservation par reference : une ligne, en_cours, 1 tentative
  select count(*), min(r.numero), min(r.tentatives) into v_n, v_numero, v_t
  from public.reserver_envois_quittance('SIM-E1') r;
  if v_n <> 1 or v_t <> 1 then
    raise exception 'ECHEC : la reservation devrait renvoyer 1 ligne, tentative 1 (%, %)', v_n, v_t;
  end if;
  if v_numero is distinct from (select numero from public.quittances where id = v_q1) then
    raise exception 'ECHEC : le numero renvoye ne correspond pas a la quittance';
  end if;
  select * into v_envoi from public.quittance_envois where quittance_id = v_q1;
  if v_envoi.statut <> 'en_cours' or v_envoi.tentatives <> 1 or v_envoi.reserve_le is null then
    raise exception 'ECHEC : la ligne devrait etre en_cours, 1 tentative, reserve_le pose';
  end if;
  raise notice 'OK 3 : reservation par reference (en_cours, tentative 1)';

  -- 4. une ligne en_cours recente n'est pas reservee deux fois
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E1');
  if v_n <> 0 then
    raise exception 'ECHEC : double reservation d''un envoi en cours';
  end if;
  raise notice 'OK 4 : pas de double reservation';

  -- 5. echec : echoue, motif conserve ; terminer sans etre en_cours renvoie false
  select public.terminer_envoi_quittance(v_q1, false, 'Brevo indisponible') into v_ok;
  if v_ok is distinct from true then
    raise exception 'ECHEC : terminer (echec) devrait renvoyer true';
  end if;
  select * into v_envoi from public.quittance_envois where quittance_id = v_q1;
  if v_envoi.statut <> 'echoue' or v_envoi.derniere_erreur <> 'Brevo indisponible'
     or v_envoi.envoye_le is not null then
    raise exception 'ECHEC : la ligne devrait etre echoue avec son motif';
  end if;
  select public.terminer_envoi_quittance(v_q1, true, null) into v_ok;
  if v_ok is distinct from false then
    raise exception 'ECHEC : terminer sur une ligne non en_cours devrait renvoyer false';
  end if;
  raise notice 'OK 5 : echec enregistre avec son motif';

  -- 6. rattrapage d'un echec, puis succes ; plus de reservation apres envoi
  select count(*), min(r.tentatives) into v_n, v_t
  from public.reserver_envois_quittance('SIM-E1') r;
  if v_n <> 1 or v_t <> 2 then
    raise exception 'ECHEC : un echec devrait etre repris, tentative 2 (%, %)', v_n, v_t;
  end if;
  select public.terminer_envoi_quittance(v_q1, true, null) into v_ok;
  if v_ok is distinct from true then
    raise exception 'ECHEC : terminer (succes) devrait renvoyer true';
  end if;
  select * into v_envoi from public.quittance_envois where quittance_id = v_q1;
  if v_envoi.statut <> 'envoye' or v_envoi.envoye_le is null or v_envoi.derniere_erreur is not null then
    raise exception 'ECHEC : la ligne devrait etre envoye, sans erreur';
  end if;
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E1');
  if v_n <> 0 then
    raise exception 'ECHEC : une quittance deja envoyee a ete reservee';
  end if;
  raise notice 'OK 6 : reprise apres echec, envoi termine, aucun renvoi';

  -- 7. reprise d'un envoi reste en_cours plus de 15 minutes
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E3');
  if v_n <> 1 then
    raise exception 'ECHEC : la quittance du don devrait etre reservee';
  end if;
  update public.quittance_envois
     set reserve_le = now() - interval '16 minutes'
   where quittance_id = v_q3;
  select count(*), min(r.tentatives) into v_n, v_t
  from public.reserver_envois_quittance('SIM-E3') r;
  if v_n <> 1 or v_t <> 2 then
    raise exception 'ECHEC : un envoi en_cours depuis 16 minutes devrait etre repris (%, %)', v_n, v_t;
  end if;
  raise notice 'OK 7 : reprise apres plantage (en_cours depuis plus de 15 minutes)';

  -- 8. plafond de 5 tentatives
  update public.quittance_envois
     set statut = 'echoue', tentatives = 5
   where quittance_id = v_q3;
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E3');
  if v_n <> 0 then
    raise exception 'ECHEC : une ligne a 5 tentatives ne doit plus etre reservee';
  end if;
  update public.quittance_envois
     set statut = 'echoue', tentatives = 4
   where quittance_id = v_q3;
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E3');
  if v_n <> 1 then
    raise exception 'ECHEC : une ligne a 4 tentatives devrait etre reservee';
  end if;
  raise notice 'OK 8 : plafond de 5 tentatives';

  -- 9. rattrapage sans reference : respect de la limite
  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay)
  values ('don', 500, 'Donateur A', 'a@test.local', 'SIM-E4');
  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay)
  values ('don', 500, 'Donateur B', 'b@test.local', 'SIM-E5');
  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay)
  values ('don', 500, 'Donateur C', 'c@test.local', 'SIM-E6');
  update public.paiements set statut = 'confirme'
   where reference_fedapay in ('SIM-E4', 'SIM-E5', 'SIM-E6');
  select count(*) into v_n from public.reserver_envois_quittance(null, 2);
  if v_n <> 2 then
    raise exception 'ECHEC : le rattrapage avec limite 2 devrait renvoyer 2 lignes (%)', v_n;
  end if;
  select count(*) into v_n from public.reserver_envois_quittance(null, 0);
  if v_n <> 1 then
    raise exception 'ECHEC : une limite de 0 devrait etre ramenee a 1 ligne (%)', v_n;
  end if;
  raise notice 'OK 9 : rattrapage sans reference, limite respectee';

  -- 10. droits : fonctions reservees a service_role, table fermee a l'API
  if has_function_privilege('anon', 'public.reserver_envois_quittance(text,integer,boolean)', 'execute')
     or has_function_privilege('authenticated', 'public.reserver_envois_quittance(text,integer,boolean)', 'execute')
     or has_function_privilege('anon', 'public.terminer_envoi_quittance(uuid,boolean,text)', 'execute')
     or has_function_privilege('authenticated', 'public.terminer_envoi_quittance(uuid,boolean,text)', 'execute') then
    raise exception 'ECHEC : une fonction d''envoi est ouverte a l''API';
  end if;
  if not has_function_privilege('service_role', 'public.reserver_envois_quittance(text,integer,boolean)', 'execute')
     or not has_function_privilege('service_role', 'public.terminer_envoi_quittance(uuid,boolean,text)', 'execute') then
    raise exception 'ECHEC : service_role ne peut pas executer les fonctions d''envoi';
  end if;
  if has_table_privilege('anon', 'public.quittance_envois', 'select,insert,update,delete,truncate')
     or has_table_privilege('authenticated', 'public.quittance_envois', 'select,insert,update,delete,truncate')
     or has_table_privilege('service_role', 'public.quittance_envois', 'select,insert,update,delete,truncate') then
    raise exception 'ECHEC : la table quittance_envois est accessible directement';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.quittance_envois'::regclass) then
    raise exception 'ECHEC : RLS non activee sur quittance_envois';
  end if;
  raise notice 'OK 10 : fonctions reservees a service_role, table fermee, RLS activee';

  -- 11. toute quittance a sa ligne de suivi (y compris celles d'avant la migration)
  select count(*) into v_n
  from public.quittances q
  left join public.quittance_envois e on e.quittance_id = q.id
  where e.quittance_id is null;
  if v_n <> 0 then
    raise exception 'ECHEC : % quittance(s) sans ligne de suivi', v_n;
  end if;
  raise notice 'OK 11 : une ligne de suivi par quittance';

  -- 12. interrupteur des paiements simules (migration 35)
  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay, mode_simulation)
  values ('don', 500, 'Donateur D', 'd@test.local', 'SIM-E7', true)
  returning id into v_pay7;
  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay, mode_simulation)
  values ('don', 500, 'Donateur E', 'e@test.local', 'SIM-E8', false)
  returning id into v_pay8;
  update public.paiements set statut = 'confirme' where id in (v_pay7, v_pay8);

  select count(*) into v_n from public.reserver_envois_quittance('SIM-E7', 1, false);
  if v_n <> 0 then
    raise exception 'ECHEC : un paiement simule a ete reserve alors que l''interrupteur est eteint';
  end if;
  select * into v_envoi from public.quittance_envois
   where quittance_id = (select id from public.quittances where paiement_id = v_pay7);
  if v_envoi.statut <> 'en_attente' or v_envoi.tentatives <> 0 or v_envoi.reserve_le is not null then
    raise exception 'ECHEC : la ligne simulee devrait rester en_attente, intacte';
  end if;
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E8', 1, false);
  if v_n <> 1 then
    raise exception 'ECHEC : un paiement non simule devrait etre reserve, interrupteur eteint';
  end if;
  select count(*) into v_n from public.reserver_envois_quittance('SIM-E7', 1, true);
  if v_n <> 1 then
    raise exception 'ECHEC : un paiement simule devrait etre reserve, interrupteur allume';
  end if;
  raise notice 'OK 12 : interrupteur des paiements simules';
end;
$$;

rollback;
