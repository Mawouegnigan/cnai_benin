-- Test de la migration 23 : fonctions de la petition
-- Execution : Get-Content supabase\tests\petition_fonctions.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Tout est annule en fin de test (ROLLBACK).
-- Les tests 1 a 11 ne dependent que de la migration 23 ; le test 12 (profil
-- rejete) est place en dernier car il manipule le statut d'un profil.
begin;

create temp table ctx (a smallint, b smallint, c smallint);
insert into ctx values (null, null, null);

-- Utilisateurs de test : b1 a b3 avec profil en_attente, b4 sans profil
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000b1', 'pfonc1@test.local'),
  ('00000000-0000-0000-0000-0000000000b2', 'pfonc2@test.local'),
  ('00000000-0000-0000-0000-0000000000b3', 'pfonc3@test.local'),
  ('00000000-0000-0000-0000-0000000000b4', 'pfonc4@test.local');

insert into public.profils (id, nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id)
select v.id, 'Test', v.prenom, v.email, v.tel, 'Test', 'Test', c.departement_id, c.id
from (values
  ('00000000-0000-0000-0000-0000000000b1'::uuid, 'Un',    'pfonc1@test.local', '0198000001'),
  ('00000000-0000-0000-0000-0000000000b2'::uuid, 'Deux',  'pfonc2@test.local', '0198000002'),
  ('00000000-0000-0000-0000-0000000000b3'::uuid, 'Trois', 'pfonc3@test.local', '0198000003')
) as v(id, prenom, email, tel)
cross join lateral (
  select c2.departement_id, c2.id
  from public.communes c2 join public.departements d on d.id = c2.departement_id
  where d.code = 'ATL' order by c2.id limit 1
) as c;

-- Petitions : C publiee puis desactivee, B brouillon, A active
do $$
declare v_a smallint; v_b smallint; v_c smallint;
begin
  insert into public.petitions (titre, texte, active)
  values ('Petition C', 'Texte de la petition C', true) returning id into v_c;
  update public.petitions set active = false where id = v_c;
  insert into public.petitions (titre, texte, active)
  values ('Petition B', 'Texte du brouillon B', false) returning id into v_b;
  insert into public.petitions (titre, texte, active)
  values ('Petition A', 'Texte de la petition A', true) returning id into v_a;
  update ctx set a = v_a, b = v_b, c = v_c;
end $$;

-- 1. Un visiteur lit les petitions publiees : A puis C, jamais le brouillon B
do $$
declare v_a smallint; v_b smallint; v_c smallint;
  v_ids smallint[]; v_nb bigint; v_sig boolean;
begin
  select a, b, c into v_a, v_b, v_c from ctx;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  select array_agg(p.id order by p.ord), max(p.nb_signatures), bool_or(p.signee)
    into v_ids, v_nb, v_sig
  from public.petitions_publiques() with ordinality
    as p(id, titre, texte, active, publiee_le, nb_signatures, signee, ord);
  reset role;
  if v_ids is distinct from array[v_a, v_c] then
    raise exception 'ECHEC 1 : petitions publiees inattendues (%)', v_ids;
  end if;
  if v_nb <> 0 or v_sig then
    raise exception 'ECHEC 1 : compteur ou indicateur inattendu (% / %)', v_nb, v_sig;
  end if;
  raise notice 'OK 1 visiteur : petitions A puis C visibles, brouillon B masque, compteur 0';
end $$;

-- 2. Les tables restent fermees a l'API (anon et authenticated)
do $$
declare v_anon boolean := false; v_auth boolean := false;
begin
  set local role anon;
  begin
    perform count(*) from public.petitions;
  exception when insufficient_privilege then
    v_anon := true;
  end;
  reset role;

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
  set local role authenticated;
  begin
    perform count(*) from public.petitions;
  exception when insufficient_privilege then
    v_auth := true;
  end;
  reset role;

  if not v_anon or not v_auth then
    raise exception 'ECHEC 2 : lecture directe de petitions possible (anon=%, authenticated=%)', v_anon, v_auth;
  end if;
  raise notice 'OK 2 la table petitions reste fermee a anon et authenticated';
end $$;

-- 3. Un visiteur ne peut pas signer
do $$
declare v_a smallint; v_refuse boolean := false; v_signe boolean := false; v_n integer;
begin
  select a into v_a from ctx;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    perform public.signer_petition(v_a);
    v_signe := true;
  exception when insufficient_privilege then
    v_refuse := true;
  end;
  reset role;
  select count(*) into v_n from public.petition_signatures;
  if v_signe or not v_refuse or v_n <> 0 then
    raise exception 'ECHEC 3 : un visiteur a pu signer (refuse=%, signatures=%)', v_refuse, v_n;
  end if;
  raise notice 'OK 3 un visiteur ne peut pas signer';
end $$;

-- 4. Un membre en attente signe la petition active
do $$
declare v_a smallint; v_res boolean; v_nb bigint; v_sig boolean; v_nb2 bigint; v_sig2 boolean;
begin
  select a into v_a from ctx;

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
  set local role authenticated;
  v_res := public.signer_petition(v_a);
  select p.nb_signatures, p.signee into v_nb, v_sig
  from public.petitions_publiques() p where p.id = v_a;
  reset role;

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
  set local role authenticated;
  select p.nb_signatures, p.signee into v_nb2, v_sig2
  from public.petitions_publiques() p where p.id = v_a;
  reset role;

  if v_res is distinct from true then
    raise exception 'ECHEC 4 : la premiere signature doit retourner vrai (%)', v_res;
  end if;
  if v_nb <> 1 or v_sig is distinct from true then
    raise exception 'ECHEC 4 : signataire : compteur % signee %', v_nb, v_sig;
  end if;
  if v_nb2 <> 1 or v_sig2 is distinct from false then
    raise exception 'ECHEC 4 : autre membre : compteur % signee %', v_nb2, v_sig2;
  end if;
  raise notice 'OK 4 signature enregistree, compteur 1, signee vrai pour le signataire seulement';
end $$;

-- 5. Signer une seconde fois ne fait rien (faux, une seule ligne)
do $$
declare v_a smallint; v_res boolean; v_nb bigint; v_lignes integer;
begin
  select a into v_a from ctx;
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
  set local role authenticated;
  v_res := public.signer_petition(v_a);
  select p.nb_signatures into v_nb from public.petitions_publiques() p where p.id = v_a;
  reset role;
  select count(*) into v_lignes from public.petition_signatures
  where petition_id = v_a and profil_id = '00000000-0000-0000-0000-0000000000b1';
  if v_res is distinct from false or v_nb <> 1 or v_lignes <> 1 then
    raise exception 'ECHEC 5 : double signature (res=%, compteur=%, lignes=%)', v_res, v_nb, v_lignes;
  end if;
  raise notice 'OK 5 double signature : faux, compteur et lignes inchanges';
end $$;

-- 6. Un second membre signe : compteur 2, visible par les deux
do $$
declare v_a smallint; v_res boolean; v_nb bigint; v_sig boolean; v_nb1 bigint;
begin
  select a into v_a from ctx;
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
  set local role authenticated;
  v_res := public.signer_petition(v_a);
  select p.nb_signatures, p.signee into v_nb, v_sig
  from public.petitions_publiques() p where p.id = v_a;
  reset role;

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
  set local role authenticated;
  select p.nb_signatures into v_nb1 from public.petitions_publiques() p where p.id = v_a;
  reset role;

  if v_res is distinct from true or v_nb <> 2 or v_sig is distinct from true or v_nb1 <> 2 then
    raise exception 'ECHEC 6 : res=%, compteurs % et %, signee %', v_res, v_nb, v_nb1, v_sig;
  end if;
  raise notice 'OK 6 deux signataires, compteur 2';
end $$;

-- 7. Petition inactive, brouillon ou inexistante : refus, aucune signature
do $$
declare v_b smallint; v_c smallint; v_n integer;
  v_refus_c boolean := false; v_refus_b boolean := false; v_refus_x boolean := false;
  v_signe boolean := false;
begin
  select b, c into v_b, v_c from ctx;
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
  set local role authenticated;
  begin
    perform public.signer_petition(v_c);
    v_signe := true;
  exception when sqlstate 'P0001' then v_refus_c := true;
  end;
  begin
    perform public.signer_petition(v_b);
    v_signe := true;
  exception when sqlstate 'P0001' then v_refus_b := true;
  end;
  begin
    perform public.signer_petition(32000::smallint);
    v_signe := true;
  exception when sqlstate 'P0001' then v_refus_x := true;
  end;
  reset role;
  select count(*) into v_n from public.petition_signatures
  where profil_id = '00000000-0000-0000-0000-0000000000b3';
  if v_signe or not (v_refus_c and v_refus_b and v_refus_x) or v_n <> 0 then
    raise exception 'ECHEC 7 : inactive=% brouillon=% inexistante=% signatures=%', v_refus_c, v_refus_b, v_refus_x, v_n;
  end if;
  raise notice 'OK 7 petition inactive, brouillon et inexistante refusees';
end $$;

-- 8. Un utilisateur sans profil ne signe pas
do $$
declare v_a smallint; v_refuse boolean := false; v_signe boolean := false; v_n integer;
begin
  select a into v_a from ctx;
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b4","role":"authenticated"}', true);
  set local role authenticated;
  begin
    perform public.signer_petition(v_a);
    v_signe := true;
  exception when insufficient_privilege then
    v_refuse := true;
  end;
  reset role;
  select count(*) into v_n from public.petition_signatures
  where profil_id = '00000000-0000-0000-0000-0000000000b4';
  if v_signe or not v_refuse or v_n <> 0 then
    raise exception 'ECHEC 8 : utilisateur sans profil (refuse=%, signatures=%)', v_refuse, v_n;
  end if;
  raise notice 'OK 8 un utilisateur sans profil ne signe pas';
end $$;

-- 9. Inscription avec petition_id : profil et signature dans la meme transaction
do $$
declare v_a smallint; v_dep smallint; v_com smallint; v_profil integer; v_sig integer; v_total integer;
begin
  select a into v_a from ctx;
  select c.departement_id, c.id into v_dep, v_com
  from public.communes c join public.departements d on d.id = c.departement_id
  where d.code = 'ATL' order by c.id limit 1;

  insert into auth.users (id, email, raw_user_meta_data) values (
    '00000000-0000-0000-0000-0000000000b5', 'pfonc5@test.local',
    jsonb_build_object('inscription', true, 'nom', 'Test', 'prenom', 'Cinq',
      'telephone', '0198000005', 'profession', 'Test', 'etablissement', 'Test',
      'departement_id', v_dep, 'commune_id', v_com, 'petition_id', v_a));

  select count(*) into v_profil from public.profils
  where id = '00000000-0000-0000-0000-0000000000b5';
  select count(*) into v_sig from public.petition_signatures
  where petition_id = v_a and profil_id = '00000000-0000-0000-0000-0000000000b5';
  select count(*) into v_total from public.petition_signatures where petition_id = v_a;
  if v_profil <> 1 or v_sig <> 1 or v_total <> 3 then
    raise exception 'ECHEC 9 : profil=% signature=% total=%', v_profil, v_sig, v_total;
  end if;
  raise notice 'OK 9 inscription avec petition_id : profil et signature crees ensemble';
end $$;

-- 10. Inscription sans petition_id : profil cree, aucune signature
do $$
declare v_a smallint; v_dep smallint; v_com smallint; v_profil integer; v_sig integer;
begin
  select a into v_a from ctx;
  select c.departement_id, c.id into v_dep, v_com
  from public.communes c join public.departements d on d.id = c.departement_id
  where d.code = 'ATL' order by c.id limit 1;

  insert into auth.users (id, email, raw_user_meta_data) values (
    '00000000-0000-0000-0000-0000000000b6', 'pfonc6@test.local',
    jsonb_build_object('inscription', true, 'nom', 'Test', 'prenom', 'Six',
      'telephone', '0198000006', 'profession', 'Test', 'etablissement', 'Test',
      'departement_id', v_dep, 'commune_id', v_com));

  select count(*) into v_profil from public.profils
  where id = '00000000-0000-0000-0000-0000000000b6';
  select count(*) into v_sig from public.petition_signatures
  where profil_id = '00000000-0000-0000-0000-0000000000b6';
  if v_profil <> 1 or v_sig <> 0 then
    raise exception 'ECHEC 10 : profil=% signatures=%', v_profil, v_sig;
  end if;
  raise notice 'OK 10 inscription sans petition_id : profil cree, aucune signature';
end $$;

-- 11. Inscription avec une petition inactive : tout le compte est refuse
do $$
declare v_c smallint; v_dep smallint; v_com smallint;
  v_cree boolean := false; v_refuse boolean := false; v_users integer; v_profils integer;
begin
  select c into v_c from ctx;
  select c.departement_id, c.id into v_dep, v_com
  from public.communes c join public.departements d on d.id = c.departement_id
  where d.code = 'ATL' order by c.id limit 1;

  begin
    insert into auth.users (id, email, raw_user_meta_data) values (
      '00000000-0000-0000-0000-0000000000b7', 'pfonc7@test.local',
      jsonb_build_object('inscription', true, 'nom', 'Test', 'prenom', 'Sept',
        'telephone', '0198000007', 'profession', 'Test', 'etablissement', 'Test',
        'departement_id', v_dep, 'commune_id', v_com, 'petition_id', v_c));
    v_cree := true;
  exception when sqlstate 'P0001' then
    v_refuse := true;
  end;

  select count(*) into v_users from auth.users
  where id = '00000000-0000-0000-0000-0000000000b7';
  select count(*) into v_profils from public.profils
  where id = '00000000-0000-0000-0000-0000000000b7';
  if v_cree or not v_refuse or v_users <> 0 or v_profils <> 0 then
    raise exception 'ECHEC 11 : compte cree malgre petition inactive (cree=%, refuse=%, users=%, profils=%)',
      v_cree, v_refuse, v_users, v_profils;
  end if;
  raise notice 'OK 11 inscription avec petition inactive : compte, profil et signature refuses';
end $$;

-- 12. Un profil rejete ne signe pas
do $$
declare v_a smallint; v_dep smallint; v_com smallint;
  v_refuse boolean := false; v_signe boolean := false; v_n integer;
begin
  select a into v_a from ctx;
  select c.departement_id, c.id into v_dep, v_com
  from public.communes c join public.departements d on d.id = c.departement_id
  where d.code = 'ATL' order by c.id limit 1;

  insert into auth.users (id, email) values
    ('00000000-0000-0000-0000-0000000000b8', 'pfonc8@test.local');
  insert into public.profils (id, nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id)
  values ('00000000-0000-0000-0000-0000000000b8', 'Test', 'Huit', 'pfonc8@test.local',
          '0198000008', 'Test', 'Test', v_dep, v_com);
  update public.profils set statut = 'rejete', motif_rejet = 'Motif de test'
  where id = '00000000-0000-0000-0000-0000000000b8';

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b8","role":"authenticated"}', true);
  set local role authenticated;
  begin
    perform public.signer_petition(v_a);
    v_signe := true;
  exception when insufficient_privilege then
    v_refuse := true;
  end;
  reset role;

  select count(*) into v_n from public.petition_signatures
  where profil_id = '00000000-0000-0000-0000-0000000000b8';
  if v_signe or not v_refuse or v_n <> 0 then
    raise exception 'ECHEC 12 : profil rejete (refuse=%, signatures=%)', v_refuse, v_n;
  end if;
  raise notice 'OK 12 un profil rejete ne signe pas';
end $$;

rollback;