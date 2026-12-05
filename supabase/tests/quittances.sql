-- Test de la migration 7 : quittances.
-- Tout est annule a la fin (rollback).
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1', 'f1@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select '00000000-0000-0000-0000-0000000000f1'::uuid, 'Test', 'Un', 'f1@test.local', '0100000031', d.id, c.id
from public.departements d
join public.communes c on c.departement_id = d.id and c.nom = 'Abomey-Calavi'
where d.code = 'ATL';

do $$
declare
  p1 constant uuid := '00000000-0000-0000-0000-0000000000f1';
  v_annee smallint := extract(year from now() at time zone 'Africa/Porto-Novo')::smallint;
  v_seq0 integer;
  v_cle text;
  v_pay1 uuid;
  v_pay2 uuid;
  v_pay3 uuid;
  v_pay4 uuid;
  v_pay5 uuid;
  v_pay6 uuid;
  v_attente uuid;
  v_q1 public.quittances%rowtype;
  v_q2 public.quittances%rowtype;
  v_q3 public.quittances%rowtype;
  v_q4 public.quittances%rowtype;
  v_q6 public.quittances%rowtype;
  v_confirme timestamptz;
  v_n integer;
begin
  select coalesce(max(dernier_numero), 0) into v_seq0
  from public.compteurs_quittance where annee = v_annee;

  -- 1. cle de controle et validation des numeros
  v_cle := public.quittance_cle_controle('202612', 'inscription', 1);
  if ((('2026121000001' || v_cle)::bigint % 97) <> 1) then
    raise exception 'ECHEC : la cle de controle ne verifie pas modulo 97';
  end if;
  if not public.quittance_numero_valide('QT-202612-INS-000001-' || v_cle) then
    raise exception 'ECHEC : un numero valide est refuse';
  end if;
  if public.quittance_numero_valide('QT-202612-INS-000001-' || lpad(((v_cle::integer + 1) % 100)::text, 2, '0')) then
    raise exception 'ECHEC : une mauvaise cle est acceptee';
  end if;
  if public.quittance_numero_valide('QT-202612-REN-000001-' || v_cle) then
    raise exception 'ECHEC : une cle d un autre type est acceptee';
  end if;
  if public.quittance_numero_valide('QT-202613-INS-000001-' || public.quittance_cle_controle('202613', 'inscription', 1)) then
    raise exception 'ECHEC : un mois 13 est accepte';
  end if;
  if public.quittance_numero_valide('QT-202612-INS-000000-00') then
    raise exception 'ECHEC : une sequence nulle est acceptee';
  end if;
  if public.quittance_numero_valide('n importe quoi') then
    raise exception 'ECHEC : un format invalide est accepte';
  end if;
  raise notice 'OK 1 : cle de controle modulo 97 et validation des numeros';

  -- 2. la confirmation emet la quittance, dans la meme transaction
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p1, 'SIM-Q1')
  returning id into v_pay1;
  if (select count(*) from public.quittances where paiement_id = v_pay1) <> 0 then
    raise exception 'ECHEC : quittance emise avant la confirmation';
  end if;
  update public.paiements set statut = 'confirme' where id = v_pay1;
  select * into v_q1 from public.quittances where paiement_id = v_pay1;
  if v_q1.id is null then
    raise exception 'ECHEC : aucune quittance emise a la confirmation';
  end if;
  select confirme_le into v_confirme from public.paiements where id = v_pay1;
  if v_q1.numero !~ ('^QT-' || to_char(v_confirme at time zone 'Africa/Porto-Novo', 'YYYYMM')
                     || '-INS-' || lpad((v_seq0 + 1)::text, 6, '0') || '-[0-9]{2}$') then
    raise exception 'ECHEC : numero inattendu : %', v_q1.numero;
  end if;
  if not public.quittance_numero_valide(v_q1.numero) then
    raise exception 'ECHEC : le numero emis ne passe pas la validation';
  end if;
  if v_q1.annee <> v_annee or v_q1.sequence <> v_seq0 + 1 then
    raise exception 'ECHEC : annee ou sequence incorrecte';
  end if;
  raise notice 'OK 2 : quittance emise a la confirmation (%)', v_q1.numero;

  -- 3. numerotation continue, tous types confondus
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('renouvellement', 2500, p1, 'SIM-Q2')
  returning id into v_pay2;
  update public.paiements set statut = 'confirme' where id = v_pay2;

  insert into public.paiements (type, montant_fcfa, reference_fedapay)
  values ('don', 500, 'SIM-Q3')
  returning id into v_pay3;
  update public.paiements set statut = 'confirme' where id = v_pay3;

  insert into public.paiements (type, montant_fcfa, donateur_nom, donateur_email, reference_fedapay)
  values ('don', 1000, 'Marie Donatrice', 'marie@test.local', 'SIM-Q4')
  returning id into v_pay4;
  update public.paiements set statut = 'confirme' where id = v_pay4;

  select * into v_q2 from public.quittances where paiement_id = v_pay2;
  select * into v_q3 from public.quittances where paiement_id = v_pay3;
  select * into v_q4 from public.quittances where paiement_id = v_pay4;
  if v_q2.sequence <> v_seq0 + 2 or v_q3.sequence <> v_seq0 + 3 or v_q4.sequence <> v_seq0 + 4 then
    raise exception 'ECHEC : numerotation non continue (% % %)', v_q2.sequence, v_q3.sequence, v_q4.sequence;
  end if;
  if v_q2.numero !~ '-REN-' or v_q3.numero !~ '-DON-' or v_q4.numero !~ '-DON-' then
    raise exception 'ECHEC : code de type incorrect';
  end if;
  raise notice 'OK 3 : numerotation continue, codes INS / REN / DON';

  -- 4. copie des informations
  if v_q1.beneficiaire_nom <> 'Un Test' or v_q1.beneficiaire_email <> 'f1@test.local' then
    raise exception 'ECHEC : beneficiaire d un membre incorrect';
  end if;
  if v_q3.beneficiaire_nom <> 'Donateur anonyme' or v_q3.beneficiaire_email is not null then
    raise exception 'ECHEC : don anonyme incorrect';
  end if;
  if v_q4.beneficiaire_nom <> 'Marie Donatrice' or v_q4.beneficiaire_email <> 'marie@test.local' then
    raise exception 'ECHEC : donateur nomme incorrect';
  end if;
  if v_q1.montant_fcfa <> 2000 or v_q1.type <> 'inscription'
     or v_q1.mode_simulation is not true or v_q1.emise_le is distinct from v_confirme then
    raise exception 'ECHEC : montant, type, mode ou date incorrects';
  end if;
  raise notice 'OK 4 : informations copiees (membre, don anonyme, donateur nomme)';

  -- 5. copie figee : un changement de nom ne touche pas la quittance
  update public.profils set nom = 'Autrenom' where id = p1;
  if (select beneficiaire_nom from public.quittances where id = v_q1.id) <> 'Un Test' then
    raise exception 'ECHEC : la quittance a suivi le changement de nom';
  end if;
  raise notice 'OK 5 : quittance figee apres changement de nom';

  -- 6. code de verification : format et unicite
  if v_q1.code_verification !~ '^[A-HJ-NP-Z2-9]{10}$' then
    raise exception 'ECHEC : format du code de verification';
  end if;
  if (select count(distinct code_verification) from public.quittances) <> (select count(*) from public.quittances) then
    raise exception 'ECHEC : codes de verification en double';
  end if;
  raise notice 'OK 6 : code de verification (10 caracteres, unique)';

  -- 7. pas de quittance pour un paiement non confirme
  insert into public.paiements (type, montant_fcfa) values ('don', 500) returning id into v_attente;
  if (select count(*) from public.quittances where paiement_id = v_attente) <> 0 then
    raise exception 'ECHEC : quittance pour un paiement en attente';
  end if;
  update public.paiements set statut = 'echoue' where id = v_attente;
  if (select count(*) from public.quittances where paiement_id = v_attente) <> 0 then
    raise exception 'ECHEC : quittance pour un paiement echoue';
  end if;
  raise notice 'OK 7 : aucune quittance sans confirmation';

  -- 8. webhook rejoue : une seule quittance
  update public.paiements set statut = 'confirme'
   where reference_fedapay = 'SIM-Q1' and statut = 'en_attente';
  get diagnostics v_n = row_count;
  if v_n <> 0 or (select count(*) from public.quittances where paiement_id = v_pay1) <> 1 then
    raise exception 'ECHEC : webhook rejoue';
  end if;
  raise notice 'OK 8 : webhook rejoue, une seule quittance';

  -- 9. quittance immuable, jamais supprimee
  begin
    update public.quittances set montant_fcfa = 1 where id = v_q1.id;
    raise exception 'ECHEC : montant modifie';
  exception when check_violation then
    raise notice 'OK 9a : montant immuable';
  end;
  begin
    update public.quittances set beneficiaire_nom = 'Pirate' where id = v_q1.id;
    raise exception 'ECHEC : beneficiaire modifie';
  exception when check_violation then
    raise notice 'OK 9b : beneficiaire immuable';
  end;
  begin
    update public.quittances set numero = v_q2.numero where id = v_q1.id;
    raise exception 'ECHEC : numero modifie';
  exception when check_violation then
    raise notice 'OK 9c : numero immuable';
  end;
  begin
    delete from public.quittances where id = v_q1.id;
    raise exception 'ECHEC : quittance supprimee';
  exception when check_violation then
    raise notice 'OK 9d : quittance non supprimable';
  end;

  -- 10. pdf_path : pose une seule fois
  update public.quittances set pdf_path = 'quittances/premier.pdf' where id = v_q1.id;
  begin
    update public.quittances set pdf_path = 'quittances/second.pdf' where id = v_q1.id;
    raise exception 'ECHEC : pdf_path modifie';
  exception when check_violation then
    raise notice 'OK 10a : pdf_path pose une seule fois';
  end;
  begin
    update public.quittances set pdf_path = null where id = v_q1.id;
    raise exception 'ECHEC : pdf_path efface';
  exception when check_violation then
    raise notice 'OK 10b : pdf_path non effacable';
  end;

  -- 11. insertion manuelle refusee pour un paiement non confirme
  insert into public.paiements (type, montant_fcfa, profil_id, reference_fedapay)
  values ('inscription', 2000, p1, 'SIM-Q-PEND')
  returning id into v_attente;
  begin
    insert into public.quittances (
      paiement_id, numero, annee, sequence, code_verification,
      type, montant_fcfa, beneficiaire_nom, mode_simulation, emise_le
    ) values (
      v_attente,
      'QT-202612-INS-000099-' || public.quittance_cle_controle('202612', 'inscription', 99),
      2026, 99, 'ABCDEFGHJK',
      'inscription', 2000, 'Faux', true, now()
    );
    raise exception 'ECHEC : quittance manuelle acceptee';
  exception when check_violation then
    raise notice 'OK 11 : quittance manuelle refusee sans paiement confirme';
  end;

  -- 12. aucun trou : une confirmation annulee rend son numero
  begin
    insert into public.paiements (type, montant_fcfa, reference_fedapay)
    values ('don', 500, 'SIM-Q5')
    returning id into v_pay5;
    update public.paiements set statut = 'confirme' where id = v_pay5;
    raise exception 'simulation d un echec apres emission' using errcode = 'P0001';
  exception when raise_exception then
    null;
  end;
  if (select dernier_numero from public.compteurs_quittance where annee = v_annee) <> v_seq0 + 4 then
    raise exception 'ECHEC : le compteur n est pas revenu en arriere';
  end if;
  insert into public.paiements (type, montant_fcfa, reference_fedapay)
  values ('don', 500, 'SIM-Q6')
  returning id into v_pay6;
  update public.paiements set statut = 'confirme' where id = v_pay6;
  select * into v_q6 from public.quittances where paiement_id = v_pay6;
  if v_q6.sequence <> v_seq0 + 5 then
    raise exception 'ECHEC : trou dans la numerotation (obtenu %)', v_q6.sequence;
  end if;
  raise notice 'OK 12 : aucun trou apres une transaction annulee';

  -- 13. une quittance par paiement confirme, ni plus ni moins
  if (select count(*) from public.paiements where statut = 'confirme')
     <> (select count(*) from public.quittances) then
    raise exception 'ECHEC : nombre de quittances different du nombre de paiements confirmes';
  end if;
  raise notice 'OK 13 : une quittance par paiement confirme';

  -- 14. tables fermees a l API
  if has_table_privilege('anon', 'public.quittances', 'select')
     or has_table_privilege('authenticated', 'public.quittances', 'truncate')
     or has_table_privilege('authenticated', 'public.quittances', 'insert')
     or has_table_privilege('authenticated', 'public.quittances', 'update')
     or has_table_privilege('authenticated', 'public.quittances', 'delete')
     or has_table_privilege('anon', 'public.compteurs_quittance', 'select')
     or has_table_privilege('authenticated', 'public.compteurs_quittance', 'select')
     or has_table_privilege('authenticated', 'public.compteurs_quittance', 'update') then
    raise exception 'ECHEC : tables de quittances accessibles a l API';
  end if;
  raise notice 'OK 14 : quittances et compteur fermes a l API';
end $$;

rollback;