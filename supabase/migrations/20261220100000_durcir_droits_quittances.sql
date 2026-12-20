-- Migration 36 : droits de service_role sur quittances.
-- Il lui faut seulement lire les quittances et poser pdf_path.
revoke all on table public.quittances from service_role;
grant select on table public.quittances to service_role;
grant update (pdf_path) on table public.quittances to service_role;
