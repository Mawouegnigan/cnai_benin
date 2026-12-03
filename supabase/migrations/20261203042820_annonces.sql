-- Migration 10 : annonces (bande d'annonce de l'accueil)
-- Principes : regles imposees en base (contraintes + trigger de garde, valables pour
-- tout le monde, y compris le proprietaire de la base). Table fermee a l'API tant que
-- la migration RLS dediee n'existe pas. Lecture publique des annonces actives et
-- ecriture reservee a l'admin national : regles de la migration RLS et du serveur.
-- Pas de periode de validite : une annonce est active ou inactive, classee par ordre.

-- ---------------------------------------------------------------------------
-- 1. Fonction pure : le lien est-il valide ?
--    Lien optionnel. Accepte : http(s)://hote..., ou un chemin interne commencant
--    par un seul "/" (ex. "/petition"). Refuse : espaces, antislash, "//", autres
--    schemas (javascript:, data:...). 500 caracteres au maximum.
-- ---------------------------------------------------------------------------
create function public.annonce_lien_valide(p_lien text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_lien is null
    or (
      length(p_lien) between 1 and 500
      and p_lien !~ '\s'
      and p_lien !~ '\\'
      and (
        p_lien ~* '^https?://[^/]+'
        or p_lien ~ '^/([^/].*)?$'
      )
    );
$$;

-- ---------------------------------------------------------------------------
-- 2. Table annonces
-- ---------------------------------------------------------------------------
create table public.annonces (
  id          uuid primary key default gen_random_uuid(),
  texte       text not null check (length(btrim(texte)) between 1 and 300),
  lien        text,
  ordre       smallint not null default 0 check (ordre >= 0),
  active      boolean not null default true,
  auteur_id   uuid,          -- pas de cle etrangere : l'annonce survit a la suppression d'un profil
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint annonces_lien_valide
    check (public.annonce_lien_valide(lien))
);

comment on table public.annonces is
  'Bande d''annonce de l''accueil. Active ou inactive, classee par ordre puis created_at. Ecriture reservee a l''admin national (serveur + RLS).';

create index annonces_actives_idx
  on public.annonces (ordre, created_at)
  where active;

create trigger trg_annonces_updated_at
  before update on public.annonces
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- 3. Garde (valable pour tout le monde)
-- ---------------------------------------------------------------------------
create function public.annonces_00_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id is distinct from old.id
     or new.created_at is distinct from old.created_at
     or new.auteur_id is distinct from old.auteur_id then
    raise exception 'id, created_at et auteur_id d''une annonce sont immuables'
      using errcode = 'P0001';
  end if;

  return new;
end;
$$;

create trigger annonces_00_garde
  before update on public.annonces
  for each row execute function public.annonces_00_garde();

-- ---------------------------------------------------------------------------
-- 4. Securite : table fermee a l'API (RLS sans policy, droits revoques)
-- ---------------------------------------------------------------------------
alter table public.annonces enable row level security;

revoke all on public.annonces from public, anon, authenticated;

revoke all on function public.annonces_00_garde() from public, anon, authenticated;
revoke all on function public.annonce_lien_valide(text) from public, anon, authenticated;