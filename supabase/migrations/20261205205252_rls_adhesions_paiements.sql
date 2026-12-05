-- Lot 4 RLS : adhesions, paiements, quittances, petition_signatures.
-- Lecture seule pour authenticated ; aucune ecriture par l'API (cle de service cote serveur).
-- reference_fedapay n'est accordee a personne (lecture admin via une fonction dediee plus tard).

-- ===== adhesions =====
grant select on public.adhesions to authenticated;

create policy adhesions_select on public.adhesions for select to authenticated
  using (
    profil_id = (select auth.uid())
    or (select public.est_admin_national())
    or profil_id in (
      select p.id from public.profils p
      where p.departement_id = (select public.perimetre_admin_departement())
    )
  );

-- ===== paiements =====
grant select (id, type, statut, montant_fcfa, profil_id, donateur_nom,
  donateur_email, mode_simulation, confirme_le, created_at, updated_at)
  on public.paiements to authenticated;

create policy paiements_select on public.paiements for select to authenticated
  using (
    profil_id = (select auth.uid())
    or (select public.est_admin_national())
  );

-- ===== quittances =====
grant select on public.quittances to authenticated;

create policy quittances_select on public.quittances for select to authenticated
  using (
    (select public.est_admin_national())
    or exists (
      select 1 from public.paiements pa
      where pa.id = quittances.paiement_id and pa.profil_id = (select auth.uid())
    )
  );

-- ===== petition_signatures =====
grant select on public.petition_signatures to authenticated;

create policy petition_signatures_select on public.petition_signatures for select to authenticated
  using (
    profil_id = (select auth.uid())
    or (select public.est_admin_national())
  );