-- Test de la migration 38 : cartes de membre (code de verification du QR).
-- Tout est annule a la fin (rollback).
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1', 'd1@test.local');

insert into public.profils (id, nom, prenom, email, telephone, departement_id, commune_id)
select '00000000-0000-0000-0000-0000000000d1'::uuid, 'Test', 'Carte', 'd1@test.local', '0100000038', d.id, c.id
from public.departements d
join public.communes c on c.departement_id = d.id and c.nom = 'Abomey-Calavi'
where d.code = 'ATL';

do $$
declare
  v_uid constant uuid := '00000000-0000-0000-0000-0000000000d1';
  v_claims constant text := '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
  v_code1 text;
  v_code2 text;
  v_ok boolean;
  v_n integer;
  v_etat text;
  v_nom text;
  v_mat text;
  v_dep text;
begin
  -- 1. anon ne peut pas obtenir de carte
  v_ok := false;
  set local role anon;
  begin
    perform public.obtenir_carte_membre();
  exception when insufficient_privilege then v_ok := true;
  end;
  reset role;
  if not v_ok then
    raise exception 'ECHEC 1 : anon peut appeler obtenir_carte_membre';
  end if;
  raise notice 'OK 1 : anon ne peut pas obtenir de carte';

  -- 2. un membre en attente n'a pas de carte
  v_ok := false;
  perform set_config('request.jwt.claims', v_claims, true);
  set local role authenticated;
  begin
    perform public.obtenir_carte_membre();
  exception when insufficient_privilege then v_ok := true;
  end;
  reset role;
  if not v_ok then
    raise exception 'ECHEC 2 : un membre en attente a obtenu une carte';
  end if;
  raise notice 'OK 2 : pas de carte pour un membre en attente';

  -- 3. membre valide : code cree puis renvoye a l'identique
  update public.profils set statut = 'valide' where id = v_uid;
  perform set_config('request.jwt.claims', v_claims, true);
  set local role authenticated;
  select public.obtenir_carte_membre() into v_code1;
  select public.obtenir_carte_membre() into v_code2;
  reset role;
  if v_code1 is null or v_code1 !~ '^[A-HJ-NP-Z2-9]{10}$' then
    raise exception 'ECHEC 3a : code invalide (%)', v_code1;
  end if;
  if v_code2 is distinct from v_code1 then
    raise exception 'ECHEC 3b : le code change entre deux appels (% puis %)', v_code1, v_code2;
  end if;
  select count(*) into v_n from public.cartes_membre
   where profil_id = v_uid and revoquee_le is null;
  if v_n <> 1 then
    raise exception 'ECHEC 3c : % carte(s) active(s) au lieu de 1', v_n;
  end if;
  raise notice 'OK 3 : code cree une fois, renvoye a l''identique, une seule carte active';

  -- 4. verification publique (anon) : identite visible pour une carte active
  set local role anon;
  select etat, membre_nom, membre_matricule, departement_nom
    into v_etat, v_nom, v_mat, v_dep
    from public.verifier_carte_membre(v_code1);
  reset role;
  if not found then
    raise exception 'ECHEC 4a : le code n''est pas reconnu par la verification';
  end if;
  if v_etat not in ('valide', 'expiree') or v_nom is distinct from 'Test'
     or v_mat is null or v_dep is null then
    raise exception 'ECHEC 4b : etat=%, nom=%, matricule=%, departement=%', v_etat, v_nom, v_mat, v_dep;
  end if;
  raise notice 'OK 4 : verification publique correcte (etat %)', v_etat;

  -- 5. codes mal formes ou inconnus : aucune ligne
  select count(*) into v_n from public.verifier_carte_membre('abc');
  if v_n <> 0 then raise exception 'ECHEC 5a : code mal forme accepte'; end if;
  select count(*) into v_n from public.verifier_carte_membre('AAAAAAAAAA');
  if v_n <> 0 then raise exception 'ECHEC 5b : code inconnu accepte'; end if;
  select count(*) into v_n from public.verifier_carte_membre(lower(v_code1));
  if v_n <> 0 then raise exception 'ECHEC 5c : code en minuscules accepte'; end if;
  raise notice 'OK 5 : codes mal formes ou inconnus refuses';

  -- 6. carte revoquee : plus d'identite, etat revoquee
  update public.cartes_membre set revoquee_le = now() where code_verification = v_code1;
  select etat, membre_nom, membre_matricule
    into v_etat, v_nom, v_mat
    from public.verifier_carte_membre(v_code1);
  if v_etat is distinct from 'revoquee' or v_nom is not null or v_mat is not null then
    raise exception 'ECHEC 6 : etat=%, nom=%, matricule=%', v_etat, v_nom, v_mat;
  end if;
  raise notice 'OK 6 : carte revoquee sans identite';

  -- 7. nouvelle carte apres revocation : nouveau code, une seule active
  perform set_config('request.jwt.claims', v_claims, true);
  set local role authenticated;
  select public.obtenir_carte_membre() into v_code2;
  reset role;
  if v_code2 is null or v_code2 = v_code1 then
    raise exception 'ECHEC 7a : pas de nouveau code apres revocation';
  end if;
  select count(*) into v_n from public.cartes_membre
   where profil_id = v_uid and revoquee_le is null;
  if v_n <> 1 then
    raise exception 'ECHEC 7b : % carte(s) active(s) au lieu de 1', v_n;
  end if;
  raise notice 'OK 7 : nouveau code apres revocation';

  -- 8. membre suspendu : etat suspendue, sans identite, plus de nouvelle carte
  update public.profils set statut = 'suspendu' where id = v_uid;
  select etat, membre_nom into v_etat, v_nom from public.verifier_carte_membre(v_code2);
  if v_etat is distinct from 'suspendue' or v_nom is not null then
    raise exception 'ECHEC 8a : etat=%, nom=%', v_etat, v_nom;
  end if;
  v_ok := false;
  perform set_config('request.jwt.claims', v_claims, true);
  set local role authenticated;
  begin
    perform public.obtenir_carte_membre();
  exception when insufficient_privilege then v_ok := true;
  end;
  reset role;
  if not v_ok then
    raise exception 'ECHEC 8b : un membre suspendu a obtenu une carte';
  end if;
  raise notice 'OK 8 : membre suspendu gere';

  -- 9. aucun acces direct a la table
  v_ok := false;
  set local role anon;
  begin
    perform count(*) from public.cartes_membre;
  exception when insufficient_privilege then v_ok := true;
  end;
  reset role;
  if not v_ok then raise exception 'ECHEC 9a : anon lit cartes_membre'; end if;
  v_ok := false;
  perform set_config('request.jwt.claims', v_claims, true);
  set local role authenticated;
  begin
    perform count(*) from public.cartes_membre;
  exception when insufficient_privilege then v_ok := true;
  end;
  reset role;
  if not v_ok then raise exception 'ECHEC 9b : authenticated lit cartes_membre'; end if;
  raise notice 'OK 9 : aucun acces direct a la table';

  -- 10. contraintes : une seule carte active, format du code
  v_ok := false;
  begin
    insert into public.cartes_membre (profil_id, code_verification) values (v_uid, 'AAAAAAAAAA');
  exception when unique_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 10a : deux cartes actives acceptees'; end if;
  v_ok := false;
  begin
    insert into public.cartes_membre (profil_id, code_verification, revoquee_le)
    values (v_uid, 'abc', now());
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 10b : code mal forme accepte en table'; end if;
  raise notice 'OK 10 : contraintes de la table';
end
$$;

rollback;
