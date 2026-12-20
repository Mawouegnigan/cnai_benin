-- Migration 37 : format de quittances.pdf_path.
-- Nul, ou {uuid en minuscules}/{numero de la meme ligne}.pdf : le chemin ne peut
-- plus sortir de ce format ni viser le fichier d'une autre quittance.
-- Le bucket quittances n'a aucune policy (acces par service_role et liens signes
-- seulement) : volontairement, aucune policy n'est ajoutee ici.
alter table public.quittances
  add constraint quittances_pdf_path_valide
  check (
    pdf_path is null
    or pdf_path ~ ('^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/' || numero || '\.pdf$')
  );
