-- Test de la migration 32 : motif de suspension (controles de structure)
-- Execution : Get-Content supabase\tests\motif_suspension.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Attendu : 7 controles distincts (1a a 1g), aucune ligne ECHEC / ERROR, puis ROLLBACK.
-- Les controles de comportement (suspension refusee sans motif, par un non national,
-- reactivation qui vide le motif) demandent des profils de test : a ajouter avec le format de garde_fous.sql.

begin;

create function pg_temp.verifie(p_nom text, p_ok boolean)
returns void language plpgsql as $$
begin
  if p_ok is true then
    raise notice 'OK %', p_nom;
  else
    raise exception 'ECHEC % : condition fausse', p_nom;
  end if;
end;
$$;

do $$
begin
  perform pg_temp.verifie('1a colonne motif_suspension de type text',
    exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'profils'
        and column_name = 'motif_suspension' and data_type = 'text'));

  perform pg_temp.verifie('1b droits de colonne : lecture et ecriture pour authenticated seulement',
    has_column_privilege('authenticated', 'public.profils', 'motif_suspension', 'select')
    and has_column_privilege('authenticated', 'public.profils', 'motif_suspension', 'update')
    and not has_column_privilege('authenticated', 'public.profils', 'motif_suspension', 'insert')
    and not has_column_privilege('anon', 'public.profils', 'motif_suspension', 'select')
    and not has_column_privilege('anon', 'public.profils', 'motif_suspension', 'update'));

  perform pg_temp.verifie('1c trigger profils_06_garde_suspension actif sur profils',
    exists (
      select 1 from pg_trigger
      where tgrelid = 'public.profils'::regclass
        and tgname = 'profils_06_garde_suspension'
        and not tgisinternal and tgenabled = 'O'));

  perform pg_temp.verifie('1d contrainte de longueur du motif',
    exists (
      select 1 from pg_constraint
      where conrelid = 'public.profils'::regclass
        and conname = 'profils_motif_suspension_longueur'));

  perform pg_temp.verifie('1e journal_profils ecrit le motif de suspension',
    pg_get_functiondef('public.journal_profils()'::regprocedure) like '%new.motif_suspension%');

  perform pg_temp.verifie('1f journal_profils garde la perte automatique de qualite',
    pg_get_functiondef('public.journal_profils()'::regprocedure) like '%perte_membre_actif%');

  perform pg_temp.verifie('1g garde reservee a l''admin national et non executable par authenticated',
    pg_get_functiondef('public.profils_garde_suspension()'::regprocedure) like '%est_admin_national%'
    and not has_function_privilege('authenticated', 'public.profils_garde_suspension()', 'execute'));
end;
$$;

rollback;
