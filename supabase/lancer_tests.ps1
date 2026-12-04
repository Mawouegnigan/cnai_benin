# Lance tous les tests SQL et affiche, pour chacun, le nombre de lignes OK et d'erreurs.
Get-ChildItem "supabase\tests\*.sql" | ForEach-Object {
  $sortie = Join-Path $env:TEMP ("all_" + $_.BaseName + ".txt")
  Get-Content $_.FullName -Raw | docker exec -i supabase_db_cnai_benin psql -U postgres -v ON_ERROR_STOP=1 > $sortie 2>&1
  $ok = (Select-String "NOTICE:  OK" $sortie).Count
  $ko = (Select-String -CaseSensitive "ECHEC|ERROR" $sortie).Count
  "{0,-28} OK={1,3}  ERREURS={2}" -f $_.Name, $ok, $ko
}