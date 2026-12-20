-- Test de la migration 37 : format de quittances.pdf_path et bucket quittances ferme.
-- Les essais d'ecriture se font sur une table temporaire (copie des contraintes),
-- rien n'est modifie dans quittances. Rollback a la fin.
begin;

do $$
declare
  v_num text;
  v_bad text;
  v_uuid constant text := '138d2848-6778-4c92-b2ce-cd40675f8f81';
begin
  -- 1. aucune policy de storage.objects ne cible quittances, ni ne vise tous les buckets
  if exists (
    select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and (
        (coalesce(qual, '') || ' ' || coalesce(with_check, '')) ilike '%quittances%'
        or (coalesce(qual, '') || ' ' || coalesce(with_check, '')) not ilike '%bucket_id%'
      )
  ) then
    raise exception 'ECHEC : une policy de storage.objects cible quittances ou tous les buckets';
  end if;
  raise notice 'OK 1 : aucune policy ne donne acces au bucket quittances';

  -- 2. le bucket quittances est prive
  if not exists (select 1 from storage.buckets where id = 'quittances' and public = false) then
    raise exception 'ECHEC : le bucket quittances est absent ou public';
  end if;
  raise notice 'OK 2 : bucket quittances prive';

  -- 3. la contrainte existe et est validee
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.quittances'::regclass
      and conname = 'quittances_pdf_path_valide' and convalidated
  ) then
    raise exception 'ECHEC : contrainte quittances_pdf_path_valide absente ou non validee';
  end if;
  raise notice 'OK 3 : contrainte presente et validee';

  -- 4. essais reels sur une copie temporaire (avec les contraintes de quittances)
  select numero into v_num from public.quittances limit 1;
  if v_num is null then
    raise exception 'ECHEC : aucune quittance locale pour l''essai';
  end if;
  create temp table t_q (like public.quittances including constraints) on commit drop;
  insert into t_q select * from public.quittances where numero = v_num;

  update t_q set pdf_path = null;
  update t_q set pdf_path = v_uuid || '/' || v_num || '.pdf';
  raise notice 'OK 4 : chemin nul et chemin conforme acceptes';

  foreach v_bad in array array[
    '',
    'x.pdf',
    '../' || v_uuid || '/' || v_num || '.pdf',
    upper(v_uuid) || '/' || v_num || '.pdf',
    v_uuid || '/' || v_num,
    v_uuid || '/' || v_num || '.PDF',
    'a/' || v_uuid || '/' || v_num || '.pdf',
    v_uuid || '/QT-202612-COT-999999-00.pdf',
    v_uuid || '/' || v_num || '.pdf/'
  ] loop
    begin
      update t_q set pdf_path = v_bad;
      raise exception 'ECHEC : chemin accepte a tort : %', v_bad;
    exception when check_violation then
      null;
    end;
  end loop;
  raise notice 'OK 5 : 9 chemins hors format refuses';
end $$;

rollback;
