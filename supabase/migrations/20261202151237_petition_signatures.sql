-- Migration 8 : petitions et petition_signatures
-- Principes : une seule petition active a la fois, texte fige des la premiere
-- signature, signatures immuables et jamais supprimees (pour tout le monde,
-- y compris le proprietaire de la base). Tables fermees a l'API.

-- ---------------------------------------------------------------------------
-- 1. Table petitions
-- ---------------------------------------------------------------------------
create table public.petitions (
  id          smallint generated always as identity primary key,
  titre       text not null check (length(btrim(titre)) between 1 and 200),
  texte       text not null check (length(btrim(texte)) > 0),
  active      boolean not null default false,
  publiee_le  timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  -- active <=> publiee_le renseignee a l'activation (une petition publiee
  -- puis desactivee garde sa date de publication)
  constraint petitions_active_publiee check (not active or publiee_le is not null)
);

comment on table public.petitions is
  'Petitions CNAI-Benin. Une seule active a la fois. Titre et texte figes des la premiere signature.';

-- Une seule petition active a la fois
create unique index petitions_une_seule_active
  on public.petitions ((true)) where active;

create trigger trg_petitions_updated_at
  before update on public.petitions
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- 2. Table petition_signatures
-- ---------------------------------------------------------------------------
create table public.petition_signatures (
  id           uuid primary key default gen_random_uuid(),
  petition_id  smallint not null references public.petitions (id) on delete restrict,
  profil_id    uuid not null references public.profils (id) on delete restrict,
  signe_le     timestamptz not null default now(),
  constraint petition_signatures_unique unique (profil_id, petition_id)
);

comment on table public.petition_signatures is
  'Signature = case cochee + date. Immuable, jamais supprimee. Distincte de profils.signature_path (image de la carte).';

create index petition_signatures_petition_idx
  on public.petition_signatures (petition_id);

-- ---------------------------------------------------------------------------
-- 3. Garde des petitions
-- ---------------------------------------------------------------------------
create function public.petitions_00_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Une petition ne se supprime jamais (desactivez-la)'
      using errcode = 'P0001';
  end if;

  if tg_op = 'INSERT' then
    -- publiee_le est fixee par la base a l'activation
    if new.active then
      new.publiee_le := now();
    else
      new.publiee_le := null;
    end if;
    return new;
  end if;

  -- UPDATE
  if new.id is distinct from old.id
     or new.created_at is distinct from old.created_at then
    raise exception 'id et created_at d''une petition sont immuables'
      using errcode = 'P0001';
  end if;

  -- Titre et texte figes des la premiere signature
  if (new.titre is distinct from old.titre or new.texte is distinct from old.texte)
     and exists (select 1 from public.petition_signatures s where s.petition_id = old.id) then
    raise exception 'Titre et texte figes : la petition a deja ete signee (creez une nouvelle petition)'
      using errcode = 'P0001';
  end if;

  -- publiee_le : fixee a la premiere activation, jamais modifiee ensuite
  if old.publiee_le is not null then
    new.publiee_le := old.publiee_le;
  elsif new.active then
    new.publiee_le := now();
  else
    new.publiee_le := null;
  end if;

  return new;
end;
$$;

create trigger petitions_00_garde
  before insert or update or delete on public.petitions
  for each row execute function public.petitions_00_garde();

-- ---------------------------------------------------------------------------
-- 4. Garde des signatures
-- ---------------------------------------------------------------------------
create function public.petition_signatures_00_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_active boolean;
begin
  if tg_op in ('UPDATE', 'DELETE') then
    raise exception 'Une signature est immuable et ne se supprime pas'
      using errcode = 'P0001';
  end if;

  -- INSERT : seule la petition active est signable
  select p.active into v_active
  from public.petitions p
  where p.id = new.petition_id;

  if v_active is distinct from true then
    raise exception 'Cette petition n''est pas active'
      using errcode = 'P0001';
  end if;

  -- signe_le est fixe par la base
  new.signe_le := now();
  return new;
end;
$$;

create trigger petition_signatures_00_garde
  before insert or update or delete on public.petition_signatures
  for each row execute function public.petition_signatures_00_garde();

-- TRUNCATE ne declenche pas les triggers de ligne : on le garde aussi
create function public.petition_signatures_00_garde_truncate()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Les signatures ne se suppriment pas'
    using errcode = 'P0001';
end;
$$;

create trigger petition_signatures_00_garde_truncate
  before truncate on public.petition_signatures
  for each statement execute function public.petition_signatures_00_garde_truncate();

-- ---------------------------------------------------------------------------
-- 5. Securite : tables fermees a l'API (RLS sans policy, droits revoques)
-- ---------------------------------------------------------------------------
alter table public.petitions enable row level security;
alter table public.petition_signatures enable row level security;

revoke all on public.petitions from public, anon, authenticated;
revoke all on public.petition_signatures from public, anon, authenticated;

revoke all on function public.petitions_00_garde() from public, anon, authenticated;
revoke all on function public.petition_signatures_00_garde() from public, anon, authenticated;
revoke all on function public.petition_signatures_00_garde_truncate() from public, anon, authenticated;