-- Test de la migration 8 : petitions et petition_signatures
-- Execution : Get-Content supabase\tests\petition.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Tout est annule en fin de test (ROLLBACK).
begin;

create temp table ctx (a smallint, b smallint);
insert into ctx values (null, null);

-- Donnees de test : deux utilisateurs et deux profils en_attente
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'petition1@test.local'),
  ('00000000-0000-0000-0000-0000000000a2', 'petition2@test.local');

insert into public.profils (id, nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id)
select '00000000-0000-0000-0000-0000000000a1', 'Test', 'Un', 'petition1@test.local', '0197000001',
       'Test', 'Test', c.departement_id, c.id
from public.communes c join public.departements d on d.id = c.departement_id
where d.code = 'ATL' order by c.id limit 1;

insert into public.profils (id, nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id)
select '00000000-0000-0000-0000-0000000000a2', 'Test', 'Deux', 'petition2@test.local', '0197000002',
       'Test', 'Test', c.departement_id, c.id
from public.communes c join public.departements d on d.id = c.departement_id
where d.code = 'ATL' order by c.id limit 1;

-- 1. Aucune petition ni signature au depart (pas de seed)
do $$
begin
  if (select count(*) from public.petitions) <> 0
     or (select count(*) from public.petition_signatures) <> 0 then
    raise exception 'ECHEC 1 : les tables ne sont pas vides au depart';
  end if;
  raise notice 'OK 1 tables vides au depart';
end $$;

-- 2. Petition A active : publiee_le fixee par la base (valeur passee ignoree)
do $$
declare v_id smallint; v_pub timestamptz;
begin
  insert into public.petitions (titre, texte, active, publiee_le)
  values ('Petition A', 'Texte de la petition A', true, '2000-01-01')
  returning id, publiee_le into v_id, v_pub;
  if v_pub is distinct from now() then
    raise exception 'ECHEC 2 : publiee_le non fixee par la base (%)', v_pub;
  end if;
  update ctx set a = v_id;
  raise notice 'OK 2 petition active creee, publiee_le fixee par la base';
end $$;

-- 3. Une seconde petition active est refusee
do $$
declare v_ok boolean := false;
begin
  begin
    insert into public.petitions (titre, texte, active) values ('Petition X', 'Texte X', true);
  exception when unique_violation then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 3 : deux petitions actives acceptees'; end if;
  raise notice 'OK 3 une seule petition active a la fois';
end $$;

-- 4. Petition B inactive : publiee_le vide
do $$
declare v_id smallint; v_pub timestamptz;
begin
  insert into public.petitions (titre, texte, active, publiee_le)
  values ('Petition B', 'Texte de la petition B', false, '2000-01-01')
  returning id, publiee_le into v_id, v_pub;
  if v_pub is not null then
    raise exception 'ECHEC 4 : publiee_le renseignee pour une petition inactive';
  end if;
  update ctx set b = v_id;
  raise notice 'OK 4 petition inactive creee sans publiee_le';
end $$;

-- 5. Signature acceptee pour un profil en_attente
do $$
declare v_a smallint; v_statut text;
begin
  select a into v_a from ctx;
  select statut::text into v_statut from public.profils
    where id = '00000000-0000-0000-0000-0000000000a1';
  if v_statut <> 'en_attente' then
    raise exception 'ECHEC 5 : le profil de test n''est pas en_attente (%)', v_statut;
  end if;
  insert into public.petition_signatures (petition_id, profil_id)
  values (v_a, '00000000-0000-0000-0000-0000000000a1');
  raise notice 'OK 5 signature acceptee pour un profil en_attente';
end $$;

-- 6. signe_le fixe par la base (valeur passee ignoree)
do $$
declare v_a smallint; v_date timestamptz;
begin
  select a into v_a from ctx;
  select signe_le into v_date from public.petition_signatures
    where petition_id = v_a and profil_id = '00000000-0000-0000-0000-0000000000a1';
  if v_date is distinct from now() then
    raise exception 'ECHEC 6 : signe_le non fixe par la base (%)', v_date;
  end if;
  raise notice 'OK 6 signe_le fixe par la base';
end $$;

-- 6b. Valeur passee ignoree : on le verifie avec le profil 2 sur A, puis on constate
--     que la signature du profil 2 est refusee plus tard (test 19) ; ici on teste
--     directement l'insertion avec une date fournie sur la petition B apres bascule (test 18).

-- 7. Doublon (meme membre, meme petition) refuse
do $$
declare v_a smallint; v_ok boolean := false;
begin
  select a into v_a from ctx;
  begin
    insert into public.petition_signatures (petition_id, profil_id)
    values (v_a, '00000000-0000-0000-0000-0000000000a1');
  exception when unique_violation then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 7 : doublon accepte'; end if;
  raise notice 'OK 7 doublon refuse';
end $$;

-- 8. Signature sur une petition inactive refusee
do $$
declare v_b smallint; v_ok boolean := false;
begin
  select b into v_b from ctx;
  begin
    insert into public.petition_signatures (petition_id, profil_id)
    values (v_b, '00000000-0000-0000-0000-0000000000a2');
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 8 : signature sur petition inactive acceptee'; end if;
  raise notice 'OK 8 petition inactive non signable';
end $$;

-- 9a. Texte fige apres la premiere signature
do $$
declare v_a smallint; v_ok boolean := false;
begin
  select a into v_a from ctx;
  begin
    update public.petitions set texte = 'Texte modifie' where id = v_a;
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 9a : texte modifiable apres signature'; end if;
  raise notice 'OK 9a texte fige apres signature';
end $$;

-- 9b. Titre fige apres la premiere signature
do $$
declare v_a smallint; v_ok boolean := false;
begin
  select a into v_a from ctx;
  begin
    update public.petitions set titre = 'Titre modifie' where id = v_a;
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 9b : titre modifiable apres signature'; end if;
  raise notice 'OK 9b titre fige apres signature';
end $$;

-- 10. Une petition non signee reste modifiable
do $$
declare v_b smallint; v_titre text;
begin
  select b into v_b from ctx;
  update public.petitions set titre = 'Petition B v2' where id = v_b
  returning titre into v_titre;
  if v_titre <> 'Petition B v2' then
    raise exception 'ECHEC 10 : petition non signee non modifiable';
  end if;
  raise notice 'OK 10 petition non signee modifiable';
end $$;

-- 11. Signature non modifiable
do $$
declare v_ok boolean := false;
begin
  begin
    update public.petition_signatures set signe_le = '2000-01-01'
    where profil_id = '00000000-0000-0000-0000-0000000000a1';
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 11 : signature modifiable'; end if;
  raise notice 'OK 11 signature non modifiable';
end $$;

-- 12. Signature non supprimable
do $$
declare v_ok boolean := false;
begin
  begin
    delete from public.petition_signatures
    where profil_id = '00000000-0000-0000-0000-0000000000a1';
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 12 : signature supprimable'; end if;
  raise notice 'OK 12 signature non supprimable';
end $$;

-- 13. TRUNCATE des signatures refuse
do $$
declare v_ok boolean := false;
begin
  begin
    truncate table public.petition_signatures;
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 13 : truncate accepte'; end if;
  raise notice 'OK 13 truncate refuse';
end $$;

-- 14. Petition non supprimable
do $$
declare v_b smallint; v_ok boolean := false;
begin
  select b into v_b from ctx;
  begin
    delete from public.petitions where id = v_b;
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 14 : petition supprimable'; end if;
  raise notice 'OK 14 petition non supprimable';
end $$;

-- 15. Profil signataire non supprimable (restrict)
do $$
declare v_ok boolean := false;
begin
  begin
    delete from public.profils where id = '00000000-0000-0000-0000-0000000000a1';
  exception when foreign_key_violation then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 15 : profil signataire supprimable'; end if;
  raise notice 'OK 15 profil signataire non supprimable';
end $$;

-- 16 et 17. Bascule A -> B, publiee_le de A conservee et non modifiable a la main
do $$
declare v_a smallint; v_b smallint; v_pub_a timestamptz; v_pub_a2 timestamptz; v_pub_b timestamptz;
begin
  select a, b into v_a, v_b from ctx;
  select publiee_le into v_pub_a from public.petitions where id = v_a;

  update public.petitions set active = false where id = v_a;
  update public.petitions set active = true where id = v_b;

  select publiee_le into v_pub_a2 from public.petitions where id = v_a;
  select publiee_le into v_pub_b from public.petitions where id = v_b;

  if v_pub_a2 is distinct from v_pub_a then
    raise exception 'ECHEC 16 : publiee_le de A modifiee par la desactivation';
  end if;
  if v_pub_b is null then
    raise exception 'ECHEC 16 : publiee_le de B non fixee a l''activation';
  end if;
  if (select count(*) from public.petitions where active) <> 1 then
    raise exception 'ECHEC 16 : il ne reste pas exactement une petition active';
  end if;
  raise notice 'OK 16 bascule de la petition active';

  update public.petitions set publiee_le = null where id = v_a;
  select publiee_le into v_pub_a2 from public.petitions where id = v_a;
  if v_pub_a2 is distinct from v_pub_a then
    raise exception 'ECHEC 17 : publiee_le modifiable a la main';
  end if;
  raise notice 'OK 17 publiee_le non modifiable a la main';
end $$;

-- 18. Meme membre, autre petition : signature acceptee, et signe_le ignore la valeur passee
do $$
declare v_b smallint; v_date timestamptz;
begin
  select b into v_b from ctx;
  insert into public.petition_signatures (petition_id, profil_id, signe_le)
  values (v_b, '00000000-0000-0000-0000-0000000000a1', '2000-01-01')
  returning signe_le into v_date;
  if v_date is distinct from now() then
    raise exception 'ECHEC 18 : signe_le non fixe par la base (%)', v_date;
  end if;
  raise notice 'OK 18 une signature par membre et par petition, signe_le fixe par la base';
end $$;

-- 19. Petition A desactivee : n'est plus signable
do $$
declare v_a smallint; v_ok boolean := false;
begin
  select a into v_a from ctx;
  begin
    insert into public.petition_signatures (petition_id, profil_id)
    values (v_a, '00000000-0000-0000-0000-0000000000a2');
  exception when raise_exception then
    v_ok := true;
  end;
  if not v_ok then raise exception 'ECHEC 19 : petition desactivee encore signable'; end if;
  raise notice 'OK 19 petition desactivee non signable';
end $$;

-- 20. Tables fermees au role anon
do $$
declare v_ok1 boolean := false; v_ok2 boolean := false;
begin
  set local role anon;
  begin
    perform 1 from public.petitions;
  exception when insufficient_privilege then
    v_ok1 := true;
  end;
  begin
    perform 1 from public.petition_signatures;
  exception when insufficient_privilege then
    v_ok2 := true;
  end;
  reset role;
  if not (v_ok1 and v_ok2) then
    raise exception 'ECHEC 20 : tables ouvertes a anon (petitions %, signatures %)', v_ok1, v_ok2;
  end if;
  raise notice 'OK 20 tables fermees a anon';
end $$;

-- 21. Tables fermees au role authenticated (lecture et ecriture)
do $$
declare v_ok1 boolean := false; v_ok2 boolean := false; v_ok3 boolean := false;
begin
  set local role authenticated;
  begin
    perform 1 from public.petitions;
  exception when insufficient_privilege then
    v_ok1 := true;
  end;
  begin
    perform 1 from public.petition_signatures;
  exception when insufficient_privilege then
    v_ok2 := true;
  end;
  begin
    insert into public.petition_signatures (petition_id, profil_id)
    values (1, '00000000-0000-0000-0000-0000000000a2');
  exception when insufficient_privilege then
    v_ok3 := true;
  end;
  reset role;
  if not (v_ok1 and v_ok2 and v_ok3) then
    raise exception 'ECHEC 21 : tables ouvertes a authenticated (%, %, %)', v_ok1, v_ok2, v_ok3;
  end if;
  raise notice 'OK 21 tables fermees a authenticated';
end $$;

rollback;