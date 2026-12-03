-- Lot 3 RLS : profils et mandats_bureau.
-- notes_admin n'est accorde a personne (lecture admin via une fonction dediee plus tard).

-- ===== profils =====
grant select (id, nom, prenom, email, telephone, profession, etablissement,
  departement_id, commune_id, photo_path, signature_path, statut, role,
  perimetre_departement_id, matricule, valide_le, valide_par, motif_rejet,
  created_at, updated_at)
  on public.profils to authenticated;

grant insert (id, nom, prenom, email, telephone, profession, etablissement,
  departement_id, commune_id, photo_path, signature_path)
  on public.profils to authenticated;

grant update (nom, prenom, telephone, profession, etablissement, departement_id,
  commune_id, photo_path, signature_path, statut, motif_rejet, notes_admin)
  on public.profils to authenticated;

create policy profils_select on public.profils for select to authenticated
  using (
    id = (select auth.uid())
    or (select public.est_admin_national())
    or departement_id = (select public.perimetre_admin_departement())
  );

create policy profils_insert on public.profils for insert to authenticated
  with check (id = (select auth.uid()));

create policy profils_update on public.profils for update to authenticated
  using (id = (select auth.uid()) or public.peut_gerer_profil(id))
  with check (id = (select auth.uid()) or public.peut_gerer_profil(id));

-- ===== mandats_bureau =====
grant select on public.mandats_bureau to authenticated;

grant insert (profil_id, poste_id, niveau, departement_id, date_debut, date_fin, cree_par)
  on public.mandats_bureau to authenticated;

grant update (poste_id, date_debut, date_fin)
  on public.mandats_bureau to authenticated;

create policy mandats_select on public.mandats_bureau for select to authenticated
  using (
    profil_id = (select auth.uid())
    or (select public.est_admin_national())
    or departement_id = (select public.perimetre_admin_departement())
  );

create policy mandats_insert_national on public.mandats_bureau for insert to authenticated
  with check ((select public.est_admin_national()) and cree_par = (select auth.uid()));

create policy mandats_insert_departement on public.mandats_bureau for insert to authenticated
  with check (
    niveau = 'departemental'
    and departement_id = (select public.perimetre_admin_departement())
    and cree_par = (select auth.uid())
    and not exists (select 1 from public.postes p where p.id = poste_id and p.confere_pouvoir)
  );

create policy mandats_update_national on public.mandats_bureau for update to authenticated
  using ((select public.est_admin_national()))
  with check ((select public.est_admin_national()));

create policy mandats_update_departement on public.mandats_bureau for update to authenticated
  using (
    niveau = 'departemental'
    and departement_id = (select public.perimetre_admin_departement())
    and not exists (select 1 from public.postes p where p.id = poste_id and p.confere_pouvoir)
  )
  with check (
    niveau = 'departemental'
    and departement_id = (select public.perimetre_admin_departement())
    and not exists (select 1 from public.postes p where p.id = poste_id and p.confere_pouvoir)
  );