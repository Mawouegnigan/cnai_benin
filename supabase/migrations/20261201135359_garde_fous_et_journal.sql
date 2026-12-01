-- Migration 4 : garde-fous sur profils + journal_admin
-- Principe : les gardes ne bloquent que les roles API (anon, authenticated).
-- Les fonctions SECURITY DEFINER (recalculer_role) et le proprietaire de la base passent.
-- Les fonctions de garde sont SECURITY INVOKER : current_user y reste le role appelant.

-- ---------------------------------------------------------------------------
-- 1. Qui peut gerer un profil ?
--    admin_national : tous les profils, sauf le sien.
--    admin_departement : les profils de role membre de son departement, sauf le sien.
-- ---------------------------------------------------------------------------
create or replace function public.peut_gerer_profil(p_cible uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profils as acteur
    join public.profils as cible on cible.id = p_cible
    where acteur.id = auth.uid()
      and acteur.statut = 'valide'
      and acteur.id <> cible.id
      and (
        acteur.role = 'admin_national'
        or (
          acteur.role = 'admin_departement'
          and cible.role = 'membre'
          and cible.departement_id = acteur.perimetre_departement_id
        )
      )
  );
$$;

revoke all on function public.peut_gerer_profil(uuid) from public, anon;
grant execute on function public.peut_gerer_profil(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Garde a l'insertion sur profils
-- ---------------------------------------------------------------------------
create or replace function public.profils_garde_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;

  if auth.uid() is null or new.id is distinct from auth.uid() then
    raise exception 'Un profil ne peut etre cree que pour l''utilisateur connecte.'
      using errcode = '42501';
  end if;

  new.statut := 'en_attente';
  new.role := 'membre';
  new.perimetre_departement_id := null;
  new.matricule := null;
  new.valide_le := null;
  new.valide_par := null;
  new.motif_rejet := null;
  new.notes_admin := null;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Garde a la mise a jour sur profils
-- ---------------------------------------------------------------------------
create or replace function public.profils_garde_update()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_acteur uuid := auth.uid();
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;

  if v_acteur is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  -- Champs reserves au systeme
  if new.id is distinct from old.id
     or new.role is distinct from old.role
     or new.perimetre_departement_id is distinct from old.perimetre_departement_id
     or new.matricule is distinct from old.matricule
     or new.valide_le is distinct from old.valide_le
     or new.valide_par is distinct from old.valide_par
     or new.created_at is distinct from old.created_at then
    raise exception 'Modification interdite : champ reserve au systeme.'
      using errcode = '42501';
  end if;

  -- Sur le profil d'un autre : droit de gestion obligatoire
  if old.id <> v_acteur and not public.peut_gerer_profil(old.id) then
    raise exception 'Modification interdite sur ce profil.' using errcode = '42501';
  end if;

  -- Changement de statut
  if new.statut is distinct from old.statut then
    if not public.peut_gerer_profil(old.id) then
      raise exception 'Seul un administrateur autorise peut changer un statut, jamais le sien.'
        using errcode = '42501';
    end if;

    if not (
      (old.statut = 'en_attente' and new.statut in ('valide', 'rejete'))
      or (old.statut = 'rejete' and new.statut = 'en_attente')
      or (old.statut = 'valide' and new.statut = 'suspendu')
      or (old.statut = 'suspendu' and new.statut = 'valide')
    ) then
      raise exception 'Transition de statut non autorisee : % vers %', old.statut, new.statut
        using errcode = '23514';
    end if;

    if new.statut = 'rejete' and nullif(btrim(coalesce(new.motif_rejet, '')), '') is null then
      raise exception 'Un motif de rejet est obligatoire.' using errcode = '23514';
    end if;

    if old.statut = 'en_attente' and new.statut = 'valide' then
      new.valide_par := v_acteur;
    end if;
  end if;

  -- Departement fige apres attribution du matricule
  if new.departement_id is distinct from old.departement_id and old.matricule is not null then
    raise exception 'Le departement ne peut plus changer apres attribution du matricule.'
      using errcode = '23514';
  end if;

  -- Notes et motif : reserves aux admins, jamais sur son propre profil
  if old.id = v_acteur
     and (new.motif_rejet is distinct from old.motif_rejet
          or new.notes_admin is distinct from old.notes_admin) then
    raise exception 'Champ reserve aux administrateurs.' using errcode = '42501';
  end if;

  return new;
end;
$$;

-- Prefixe 00 : ces gardes doivent s'executer AVANT le trigger du matricule (ordre alphabetique)
create trigger profils_00_garde_insert
  before insert on public.profils
  for each row execute function public.profils_garde_insert();

create trigger profils_00_garde_update
  before update on public.profils
  for each row execute function public.profils_garde_update();

-- ---------------------------------------------------------------------------
-- 4. Journal d'administration
-- ---------------------------------------------------------------------------
create type public.action_admin as enum (
  'validation',
  'rejet',
  'suspension',
  'reactivation',
  'reouverture',
  'changement_role',
  'mandat_cree',
  'mandat_termine',
  'mandat_modifie'
);

-- Pas de cle etrangere sur acteur_id / cible_profil_id : l'historique doit survivre
-- a une eventuelle suppression de profil.
create table public.journal_admin (
  id uuid primary key default gen_random_uuid(),
  acteur_id uuid,
  action public.action_admin not null,
  cible_profil_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp()
);

create index journal_admin_cible_idx on public.journal_admin (cible_profil_id, created_at desc);
create index journal_admin_acteur_idx on public.journal_admin (acteur_id, created_at desc);
create index journal_admin_date_idx on public.journal_admin (created_at desc);

alter table public.journal_admin enable row level security;
revoke all on public.journal_admin from public, anon, authenticated;

-- Lecture seule pour tout role API (en plus des droits revoques)
create or replace function public.journal_admin_immuable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Le journal est en lecture seule.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger journal_admin_immuable
  before update or delete on public.journal_admin
  for each row execute function public.journal_admin_immuable();

-- ---------------------------------------------------------------------------
-- 5. Triggers qui alimentent le journal
-- ---------------------------------------------------------------------------
create or replace function public.journal_profils()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_action public.action_admin;
begin
  if new.statut is distinct from old.statut then
    v_action := (
      case new.statut
        when 'valide' then
          case when old.statut = 'suspendu' then 'reactivation' else 'validation' end
        when 'rejete' then 'rejet'
        when 'suspendu' then 'suspension'
        else 'reouverture'
      end
    )::public.action_admin;

    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      auth.uid(),
      v_action,
      new.id,
      jsonb_build_object(
        'ancien_statut', old.statut::text,
        'nouveau_statut', new.statut::text,
        'matricule', new.matricule,
        'motif_rejet', case when new.statut = 'rejete' then new.motif_rejet else null end
      )
    );
  end if;

  if new.role is distinct from old.role
     or new.perimetre_departement_id is distinct from old.perimetre_departement_id then
    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      auth.uid(),
      'changement_role',
      new.id,
      jsonb_build_object(
        'ancien_role', old.role::text,
        'nouveau_role', new.role::text,
        'ancien_perimetre', old.perimetre_departement_id,
        'nouveau_perimetre', new.perimetre_departement_id
      )
    );
  end if;

  return null;
end;
$$;

create trigger profils_zz_journal
  after update on public.profils
  for each row
  when (
    old.statut is distinct from new.statut
    or old.role is distinct from new.role
    or old.perimetre_departement_id is distinct from new.perimetre_departement_id
  )
  execute function public.journal_profils();

create or replace function public.journal_mandats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      auth.uid(),
      'mandat_cree',
      new.profil_id,
      jsonb_build_object(
        'mandat_id', new.id,
        'poste_id', new.poste_id,
        'niveau', new.niveau::text,
        'departement_id', new.departement_id,
        'date_debut', new.date_debut
      )
    );
  else
    insert into public.journal_admin (acteur_id, action, cible_profil_id, details)
    values (
      auth.uid(),
      case
        when old.date_fin is null and new.date_fin is not null then 'mandat_termine'
        else 'mandat_modifie'
      end::public.action_admin,
      new.profil_id,
      jsonb_build_object(
        'mandat_id', new.id,
        'poste_id', new.poste_id,
        'niveau', new.niveau::text,
        'departement_id', new.departement_id,
        'ancienne_date_fin', old.date_fin,
        'nouvelle_date_fin', new.date_fin
      )
    );
  end if;
  return null;
end;
$$;

create trigger mandats_bureau_zz_journal_insert
  after insert on public.mandats_bureau
  for each row execute function public.journal_mandats();

create trigger mandats_bureau_zz_journal_update
  after update on public.mandats_bureau
  for each row
  when (old.date_fin is distinct from new.date_fin)
  execute function public.journal_mandats();

-- ---------------------------------------------------------------------------
-- 6. Privileges sur les fonctions de trigger
-- ---------------------------------------------------------------------------
revoke all on function public.profils_garde_insert() from public, anon, authenticated;
revoke all on function public.profils_garde_update() from public, anon, authenticated;
revoke all on function public.journal_admin_immuable() from public, anon, authenticated;
revoke all on function public.journal_profils() from public, anon, authenticated;
revoke all on function public.journal_mandats() from public, anon, authenticated;