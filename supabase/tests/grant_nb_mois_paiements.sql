-- Test de la migration 31 : lecture de paiements.nb_mois par le membre
-- Execution : Get-Content supabase\tests\grant_nb_mois_paiements.sql -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1
-- Attendu : 4 controles distincts (1a a 1d), aucune ligne ECHEC / ERROR, puis ROLLBACK.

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
  perform pg_temp.verifie('1a authenticated lit nb_mois',
    has_column_privilege('authenticated', 'public.paiements', 'nb_mois', 'select'));
  perform pg_temp.verifie('1b anon ne lit pas nb_mois',
    not has_column_privilege('anon', 'public.paiements', 'nb_mois', 'select'));
  perform pg_temp.verifie('1c authenticated ne peut pas ecrire nb_mois',
    not has_column_privilege('authenticated', 'public.paiements', 'nb_mois', 'insert')
    and not has_column_privilege('authenticated', 'public.paiements', 'nb_mois', 'update'));
  perform pg_temp.verifie('1d authenticated lit toujours les colonnes de la page',
    has_column_privilege('authenticated', 'public.paiements', 'id', 'select')
    and has_column_privilege('authenticated', 'public.paiements', 'type', 'select')
    and has_column_privilege('authenticated', 'public.paiements', 'montant_fcfa', 'select')
    and has_column_privilege('authenticated', 'public.paiements', 'confirme_le', 'select')
    and has_column_privilege('authenticated', 'public.paiements', 'profil_id', 'select')
    and has_column_privilege('authenticated', 'public.paiements', 'statut', 'select'));
end;
$$;

rollback;


