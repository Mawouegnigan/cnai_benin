-- Lecture de nb_mois par le membre (page /espace/cotisation).
-- La RLS existante limite toujours chaque membre à ses propres paiements.
grant select (nb_mois) on public.paiements to authenticated;
