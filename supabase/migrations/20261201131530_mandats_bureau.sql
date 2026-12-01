-- Migration 3 : mandats de bureau et synchronisation automatique du rôle
-- Un mandat relie un membre à un poste d'un bureau (départemental ou national).
-- Le rôle admin découle des mandats : jamais saisi à la main.
-- Pas de policy RLS ici : la table reste fermée à l'API (migration RLS ultérieure).

-- ---------------------------------------------------------------
-- mandats_bureau
-- date_fin vide = mandat en cours
-- ---------------------------------------------------------------
create table public.mandats_bureau (
  id uuid primary key default gen_random_uuid(),
  profil_id uuid not null references public.profils (id) on delete restrict,
  poste_id smallint not null references public.postes (id) on delete restrict,
  niveau public.niveau_bureau not null,
  departement_id smallint references public.departements (id) on delete restrict,
  date_debut date not null default current_date,
  date_fin date,
  cree_par uuid references public.profils (id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  -- bureau départemental : département obligatoire ; bureau national : aucun
  constraint mandats_niveau_departement_coherent
    check ((niveau = 'departemental') = (departement_id is not null)),
  constraint mandats_dates_coherentes
    check (date_fin is null or date_fin >= date_debut)
);

-- Un seul titulaire en cours par poste et par bureau
create unique index mandats_titulaire_unique
  on public.mandats_bureau (poste_id, niveau, coalesce(departement_id, 0::smallint))
  where date_fin is null;

-- Un seul poste en cours par personne et par niveau
create unique index mandats_une_fonction_par_niveau_unique
  on public.mandats_bureau (profil_id, niveau)
  where date_fin is null;

create index mandats_profil_idx on public.mandats_bureau (profil_id);

create trigger trg_mandats_updated_at
  before update on public.mandats_bureau
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- Validation d'un mandat
-- À la création : membre validé, poste actif et valable à ce niveau,
--                 département du bureau = département du membre.
-- Ensuite : seule la date de fin peut changer.
-- ---------------------------------------------------------------
create function public.mandats_valider()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_statut public.statut_membre;
  v_departement smallint;
  v_niveaux public.niveau_bureau[];
  v_actif boolean;
begin
  if tg_op = 'UPDATE' then
    if new.profil_id <> old.profil_id
       or new.poste_id <> old.poste_id
       or new.niveau <> old.niveau
       or new.departement_id is distinct from old.departement_id
       or new.date_debut <> old.date_debut then
      raise exception 'Seule la date de fin d''un mandat peut être modifiée'
        using errcode = '23514';
    end if;
    return new;
  end if;

  select statut, departement_id into v_statut, v_departement
  from public.profils where id = new.profil_id;

  if v_statut is distinct from 'valide' then
    raise exception 'Seul un membre validé peut recevoir un mandat'
      using errcode = '23514';
  end if;

  select niveaux, actif into v_niveaux, v_actif
  from public.postes where id = new.poste_id;

  if not coalesce(v_actif, false) or not (new.niveau = any (v_niveaux)) then
    raise exception 'Ce poste n''existe pas à ce niveau ou n''est plus actif'
      using errcode = '23514';
  end if;

  if new.niveau = 'departemental' and v_departement is distinct from new.departement_id then
    raise exception 'Un membre ne peut siéger que dans le bureau de son département'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

revoke all on function public.mandats_valider() from public, anon, authenticated;

create trigger trg_mandats_valider
  before insert or update on public.mandats_bureau
  for each row execute function public.mandats_valider();

-- ---------------------------------------------------------------
-- Synchronisation du rôle à partir des mandats en cours
--   mandat national sur un poste qui confère le pouvoir -> admin_national
--   sinon mandat départemental sur un tel poste          -> admin_departement
--   sinon                                                -> membre
-- Seul un membre au statut « valide » peut avoir un rôle admin.
-- ---------------------------------------------------------------
create function public.recalculer_role(p_profil_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_national boolean;
  v_departement smallint;
  v_role public.role_type;
  v_perimetre smallint;
begin
  select
    coalesce(bool_or(m.niveau = 'national'), false),
    min(m.departement_id) filter (where m.niveau = 'departemental')
  into v_national, v_departement
  from public.mandats_bureau m
  join public.postes po on po.id = m.poste_id
  join public.profils pr on pr.id = m.profil_id
  where m.profil_id = p_profil_id
    and m.date_fin is null
    and po.confere_pouvoir
    and pr.statut = 'valide';

  if v_national then
    v_role := 'admin_national';
    v_perimetre := null;
  elsif v_departement is not null then
    v_role := 'admin_departement';
    v_perimetre := v_departement;
  else
    v_role := 'membre';
    v_perimetre := null;
  end if;

  update public.profils
     set role = v_role,
         perimetre_departement_id = v_perimetre
   where id = p_profil_id
     and (role, perimetre_departement_id) is distinct from (v_role, v_perimetre);
end;
$$;

revoke all on function public.recalculer_role(uuid) from public, anon, authenticated;

-- Après création ou fin d'un mandat
create function public.mandats_apres_modification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.recalculer_role(new.profil_id);
  return null;
end;
$$;

revoke all on function public.mandats_apres_modification() from public, anon, authenticated;

create trigger trg_mandats_synchroniser_role
  after insert or update on public.mandats_bureau
  for each row execute function public.mandats_apres_modification();

-- Après un changement de statut du membre (suspension, réactivation...)
create function public.profils_apres_changement_statut()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.recalculer_role(new.id);
  return null;
end;
$$;

revoke all on function public.profils_apres_changement_statut() from public, anon, authenticated;

create trigger trg_profils_synchroniser_role
  after update of statut on public.profils
  for each row
  when (old.statut is distinct from new.statut)
  execute function public.profils_apres_changement_statut();

-- Après un changement de postes.confere_pouvoir
create function public.postes_apres_changement_pouvoir()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_profil uuid;
begin
  for v_profil in
    select profil_id from public.mandats_bureau
    where poste_id = new.id and date_fin is null
  loop
    perform public.recalculer_role(v_profil);
  end loop;
  return null;
end;
$$;

revoke all on function public.postes_apres_changement_pouvoir() from public, anon, authenticated;

create trigger trg_postes_synchroniser_roles
  after update of confere_pouvoir on public.postes
  for each row
  when (old.confere_pouvoir is distinct from new.confere_pouvoir)
  execute function public.postes_apres_changement_pouvoir();

-- ---------------------------------------------------------------
-- Sécurité : RLS activée, aucun accès API tant que les policies n'existent pas
-- ---------------------------------------------------------------
alter table public.mandats_bureau enable row level security;
revoke all on public.mandats_bureau from anon, authenticated;