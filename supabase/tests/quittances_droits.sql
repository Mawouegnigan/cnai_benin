-- Test de la migration 36 : droits de service_role sur quittances.
-- Aucune donnee n'est modifiee (lecture des droits), rollback a la fin.
begin;

do $$
declare
  v_col text;
begin
  -- 1. service_role lit toujours les quittances
  if not has_table_privilege('service_role', 'public.quittances', 'select') then
    raise exception 'ECHEC : service_role ne peut plus lire quittances';
  end if;
  raise notice 'OK 1 : service_role peut lire quittances';

  -- 2. aucun autre droit sur la table entiere
  if has_table_privilege('service_role', 'public.quittances',
       'insert,update,delete,truncate,trigger,references') then
    raise exception 'ECHEC : service_role garde un droit trop large sur quittances';
  end if;
  raise notice 'OK 2 : pas de droit d''ecriture sur la table entiere';

  -- 3. service_role peut poser pdf_path
  if not has_column_privilege('service_role', 'public.quittances', 'pdf_path', 'update') then
    raise exception 'ECHEC : service_role ne peut plus poser pdf_path';
  end if;
  raise notice 'OK 3 : service_role peut mettre a jour pdf_path';

  -- 4. aucun droit d'ecriture sur une autre colonne
  select a.attname into v_col
  from pg_attribute a
  where a.attrelid = 'public.quittances'::regclass
    and a.attnum > 0 and not a.attisdropped and a.attname <> 'pdf_path'
    and (has_column_privilege('service_role', 'public.quittances', a.attname, 'update')
      or has_column_privilege('service_role', 'public.quittances', a.attname, 'insert')
      or has_column_privilege('service_role', 'public.quittances', a.attname, 'references'))
  limit 1;
  if v_col is not null then
    raise exception 'ECHEC : service_role a un droit sur la colonne %', v_col;
  end if;
  raise notice 'OK 4 : pdf_path est la seule colonne modifiable';

  -- 5. l'API (anon, authenticated) n'ecrit pas dans quittances
  if has_table_privilege('anon', 'public.quittances', 'select,insert,update,delete,truncate')
     or has_table_privilege('authenticated', 'public.quittances', 'insert,update,delete,truncate') then
    raise exception 'ECHEC : quittances est modifiable depuis l''API';
  end if;
  raise notice 'OK 5 : anon et authenticated n''ecrivent pas dans quittances';
end $$;

rollback;
