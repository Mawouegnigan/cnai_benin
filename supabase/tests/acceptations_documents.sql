-- Test de la migration 24 : acceptation des documents officiels a l'inscription
-- Execution : Get-Content supabase\tests\acceptations_documents.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Tout est annule en fin de test (ROLLBACK).

begin;

create temp table ctx (dep smallint, com smallint);
insert into ctx
select c.departement_id, c.id
from public.communes c join public.departements d on d.id = c.departement_id
where d.code = 'ATL' order by c.id limit 1;

-- Metadonnees d'inscription ; un argument nul retire la cle correspondante.
create function pg_temp.meta(p_prenom text, p_tel text, p_statuts text, p_reglement text)
returns jsonb language sql as $f$
  select jsonb_strip_nulls(jsonb_build_object(
    'inscription', true, 'nom', 'Test', 'prenom', p_prenom,
    'telephone', p_tel, 'profession', 'Test', 'etablissement', 'Test',
    'departement_id', c.dep, 'commune_id', c.com,
    'statuts_version', p_statuts, 'reglement_version', p_reglement))
  from ctx c
$f$;

-- Tente la creation d'un compte : renvoie 'cree' ou le code d'erreur.
create function pg_temp.tente(p_id uuid, p_email text, p_meta jsonb)
returns text language plpgsql as $f$
begin
  insert into auth.users (id, email, raw_user_meta_data) values (p_id, p_email, p_meta);
  return 'cree';
exception when others then
  return sqlstate;
end $f$;

-- Nombre de traces laissees par un compte : utilisateur, profil, acceptations.
create function pg_temp.traces(p_id uuid)
returns integer language sql as $f$
  select (select count(*) from auth.users where id = p_id)::integer
       + (select count(*) from public.profils where id = p_id)::integer
       + (select count(*) from public.acceptations_documents where profil_id = p_id)::integer
$f$;

-- 1. Les deux documents ont une version courante 2025-05-24
do $$
declare v_n integer; v_ok integer;
begin
  select count(*) into v_n from public.documents_versions where courante;
  select count(*) into v_ok from public.documents_versions
  where courante and version = '2025-05-24' and document in ('statuts', 'reglement');
  if v_n <> 2 or v_ok <> 2 then
    raise exception 'ECHEC 1 : versions courantes inattendues (courantes=%, conformes=%)', v_n, v_ok;
  end if;
  raise notice 'OK 1 statuts et reglement : version courante 2025-05-24';
end $$;

-- 2. Inscription valide : profil et deux acceptations dans la meme transaction
do $$
declare v_profil integer; v_acc integer; v_s integer; v_r integer; v_dates integer;
begin
  insert into auth.users (id, email, raw_user_meta_data) values (
    '00000000-0000-0000-0000-0000000000c1', 'acc1@test.local',
    pg_temp.meta('Un', '0197000001', '2025-05-24', '2025-05-24'));
  select count(*) into v_profil from public.profils
  where id = '00000000-0000-0000-0000-0000000000c1';
  select count(*) into v_acc from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c1';
  select count(*) into v_s from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c1'
    and document = 'statuts' and version = '2025-05-24';
  select count(*) into v_r from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c1'
    and document = 'reglement' and version = '2025-05-24';
  select count(*) into v_dates from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c1' and accepte_le is not null;
  if v_profil <> 1 or v_acc <> 2 or v_s <> 1 or v_r <> 1 or v_dates <> 2 then
    raise exception 'ECHEC 2 : profil=% acceptations=% statuts=% reglement=% dates=%',
      v_profil, v_acc, v_s, v_r, v_dates;
  end if;
  raise notice 'OK 2 inscription valide : profil et deux acceptations datees';
end $$;

-- 3. Sans statuts_version : tout est refuse
do $$
declare r text; n integer;
begin
  r := pg_temp.tente('00000000-0000-0000-0000-0000000000c2', 'acc2@test.local',
    pg_temp.meta('Deux', '0197000002', null, '2025-05-24'));
  n := pg_temp.traces('00000000-0000-0000-0000-0000000000c2');
  if r <> 'P0001' or n <> 0 then
    raise exception 'ECHEC 3 : sans statuts (resultat=%, traces=%)', r, n;
  end if;
  raise notice 'OK 3 sans acceptation des statuts : compte refuse, aucune trace';
end $$;

-- 4. Sans reglement_version : tout est refuse
do $$
declare r text; n integer;
begin
  r := pg_temp.tente('00000000-0000-0000-0000-0000000000c3', 'acc3@test.local',
    pg_temp.meta('Trois', '0197000003', '2025-05-24', null));
  n := pg_temp.traces('00000000-0000-0000-0000-0000000000c3');
  if r <> 'P0001' or n <> 0 then
    raise exception 'ECHEC 4 : sans reglement (resultat=%, traces=%)', r, n;
  end if;
  raise notice 'OK 4 sans acceptation du reglement : compte refuse, aucune trace';
end $$;

-- 5. Version inconnue : tout est refuse
do $$
declare r text; n integer;
begin
  r := pg_temp.tente('00000000-0000-0000-0000-0000000000c4', 'acc4@test.local',
    pg_temp.meta('Quatre', '0197000004', '1999-01-01', '2025-05-24'));
  n := pg_temp.traces('00000000-0000-0000-0000-0000000000c4');
  if r <> 'P0001' or n <> 0 then
    raise exception 'ECHEC 5 : version inconnue (resultat=%, traces=%)', r, n;
  end if;
  raise notice 'OK 5 version inconnue : compte refuse, aucune trace';
end $$;

-- 6. Ancienne version, plus courante : tout est refuse
do $$
declare r text; n integer;
begin
  insert into public.documents_versions (document, version, courante)
  values ('statuts', '2024-01-01', false);
  r := pg_temp.tente('00000000-0000-0000-0000-0000000000c5', 'acc5@test.local',
    pg_temp.meta('Cinq', '0197000005', '2024-01-01', '2025-05-24'));
  n := pg_temp.traces('00000000-0000-0000-0000-0000000000c5');
  if r <> 'P0001' or n <> 0 then
    raise exception 'ECHEC 6 : version non courante (resultat=%, traces=%)', r, n;
  end if;
  raise notice 'OK 6 version non courante : compte refuse, aucune trace';
end $$;

-- 7. Sans marqueur d'inscription : ni profil ni acceptation
do $$
declare v_profils integer; v_acc integer;
begin
  insert into auth.users (id, email, raw_user_meta_data) values (
    '00000000-0000-0000-0000-0000000000c6', 'acc6@test.local',
    pg_temp.meta('Six', '0197000006', '2025-05-24', '2025-05-24') - 'inscription');
  select count(*) into v_profils from public.profils
  where id = '00000000-0000-0000-0000-0000000000c6';
  select count(*) into v_acc from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c6';
  if v_profils <> 0 or v_acc <> 0 then
    raise exception 'ECHEC 7 : sans marqueur (profils=%, acceptations=%)', v_profils, v_acc;
  end if;
  raise notice 'OK 7 sans marqueur d''inscription : aucun profil, aucune acceptation';
end $$;

-- 8. Les deux tables de documents restent fermees a anon ; documents_versions aussi a authenticated
do $$
declare v_a1 boolean := false; v_a2 boolean := false; v_u1 boolean := false;
begin
  set local role anon;
  begin
    perform count(*) from public.documents_versions;
  exception when insufficient_privilege then v_a1 := true;
  end;
  begin
    perform count(*) from public.acceptations_documents;
  exception when insufficient_privilege then v_a2 := true;
  end;
  reset role;

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
  set local role authenticated;
  begin
    perform count(*) from public.documents_versions;
  exception when insufficient_privilege then v_u1 := true;
  end;
  reset role;

  if not v_a1 or not v_a2 or not v_u1 then
    raise exception 'ECHEC 8 : acces direct possible (anon versions=%, anon acceptations=%, authenticated versions=%)',
      v_a1, v_a2, v_u1;
  end if;
  raise notice 'OK 8 tables de documents fermees comme prevu';
end $$;

-- 9. Un membre ne lit que ses propres acceptations
do $$
declare v_propres integer; v_autres integer;
begin
  insert into auth.users (id, email, raw_user_meta_data) values (
    '00000000-0000-0000-0000-0000000000c7', 'acc7@test.local',
    pg_temp.meta('Sept', '0197000007', '2025-05-24', '2025-05-24'));

  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
  set local role authenticated;
  select count(*) into v_propres from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c1';
  select count(*) into v_autres from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c7';
  reset role;

  if v_propres <> 2 or v_autres <> 0 then
    raise exception 'ECHEC 9 : lecture (propres=%, autres=%)', v_propres, v_autres;
  end if;
  raise notice 'OK 9 un membre lit ses deux acceptations et aucune autre';
end $$;

-- 10. Aucune ecriture par l'API sur les acceptations
do $$
declare v_ins boolean := false; v_upd boolean := false; v_del boolean := false; v_n integer;
begin
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
  set local role authenticated;
  begin
    insert into public.acceptations_documents (profil_id, document, version)
    values ('00000000-0000-0000-0000-0000000000c1', 'statuts', '2025-05-24');
  exception when insufficient_privilege then v_ins := true;
  end;
  begin
    update public.acceptations_documents set version = '2025-05-24';
  exception when insufficient_privilege then v_upd := true;
  end;
  begin
    delete from public.acceptations_documents;
  exception when insufficient_privilege then v_del := true;
  end;
  reset role;

  select count(*) into v_n from public.acceptations_documents
  where profil_id = '00000000-0000-0000-0000-0000000000c1';
  if not (v_ins and v_upd and v_del) or v_n <> 2 then
    raise exception 'ECHEC 10 : ecriture possible (insert=%, update=%, delete=%, lignes=%)',
      v_ins, v_upd, v_del, v_n;
  end if;
  raise notice 'OK 10 aucune ecriture possible par l''API';
end $$;

-- 11. Une acceptation ne peut pas etre enregistree deux fois
do $$
declare v_doublon boolean := false;
begin
  begin
    insert into public.acceptations_documents (profil_id, document, version)
    values ('00000000-0000-0000-0000-0000000000c1', 'statuts', '2025-05-24');
  exception when unique_violation then v_doublon := true;
  end;
  if not v_doublon then
    raise exception 'ECHEC 11 : doublon d''acceptation accepte';
  end if;
  raise notice 'OK 11 doublon d''acceptation refuse';
end $$;

-- 12. Un profil qui a des acceptations ne peut pas etre supprime
do $$
declare v_refuse boolean := false; v_n integer;
begin
  begin
    delete from public.profils where id = '00000000-0000-0000-0000-0000000000c1';
  exception when foreign_key_violation then v_refuse := true;
  end;
  select count(*) into v_n from public.profils
  where id = '00000000-0000-0000-0000-0000000000c1';
  if not v_refuse or v_n <> 1 then
    raise exception 'ECHEC 12 : suppression du profil (refuse=%, profil=%)', v_refuse, v_n;
  end if;
  raise notice 'OK 12 profil avec acceptations : suppression refusee';
end $$;

-- 13. Contraintes de documents_versions : document connu, une seule version courante
do $$
declare v_doc boolean := false; v_courante boolean := false; v_format boolean := false;
begin
  begin
    insert into public.documents_versions (document, version, courante)
    values ('autre', '2025-05-24', false);
  exception when check_violation then v_doc := true;
  end;
  begin
    insert into public.documents_versions (document, version, courante)
    values ('statuts', '2023-01-01', true);
  exception when unique_violation then v_courante := true;
  end;
  begin
    insert into public.documents_versions (document, version, courante)
    values ('statuts', 'v2', false);
  exception when check_violation then v_format := true;
  end;
  if not (v_doc and v_courante and v_format) then
    raise exception 'ECHEC 13 : document=% courante=% format=%', v_doc, v_courante, v_format;
  end if;
  raise notice 'OK 13 document connu, une seule version courante, version datee';
end $$;

rollback;