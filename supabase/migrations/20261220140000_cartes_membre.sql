-- ---------------------------------------------------------------
-- Cartes de membre : code de verification aleatoire par carte.
-- Le code (meme format que les quittances) est imprime dans le QR
-- de la carte. Une seule carte active par membre ; une carte
-- revoquee cesse de se verifier. Aucun acces direct a la table :
-- tout passe par deux fonctions.
-- ---------------------------------------------------------------
create table public.cartes_membre (
  id uuid primary key default gen_random_uuid(),
  profil_id uuid not null references public.profils (id) on delete restrict,
  code_verification text not null unique,
  emise_le timestamptz not null default now(),
  revoquee_le timestamptz,
  constraint cartes_membre_code_format
    check (code_verification ~ '^[A-HJ-NP-Z2-9]{10}$')
);

create unique index cartes_membre_une_active
  on public.cartes_membre (profil_id)
  where revoquee_le is null;

alter table public.cartes_membre enable row level security;

revoke all on public.cartes_membre from anon, authenticated, service_role;

-- ---------------------------------------------------------------
-- Code de la carte du membre connecte : cree a la premiere demande,
-- puis renvoye tel quel (idempotent). Reserve aux membres valides.
-- ---------------------------------------------------------------
create function public.obtenir_carte_membre()
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_statut public.statut_membre;
  v_code text;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '28000';
  end if;

  select p.statut into v_statut from public.profils p where p.id = v_uid;
  if v_statut is distinct from 'valide'::public.statut_membre then
    raise exception 'La carte est reservee aux membres valides.' using errcode = '42501';
  end if;

  loop
    select c.code_verification into v_code
      from public.cartes_membre c
     where c.profil_id = v_uid and c.revoquee_le is null;
    if found then
      return v_code;
    end if;

    v_code := public.quittances_generer_code();
    begin
      insert into public.cartes_membre (profil_id, code_verification)
      values (v_uid, v_code);
      return v_code;
    exception when unique_violation then
      null; -- code deja pris ou carte creee entre-temps : on recommence
    end;
  end loop;
end;
$$;

revoke all on function public.obtenir_carte_membre() from public, anon, authenticated;
grant execute on function public.obtenir_carte_membre() to authenticated;

-- ---------------------------------------------------------------
-- Verification publique d'un code. Ne renvoie jamais de telephone
-- ni d'e-mail ; l'identite n'est donnee que pour une carte active
-- d'un membre valide. Un code inconnu ou mal forme ne renvoie rien.
-- ---------------------------------------------------------------
create function public.verifier_carte_membre(p_code text)
returns table (
  etat text,
  membre_nom text,
  membre_prenom text,
  membre_matricule text,
  departement_nom text,
  valable_jusqu date
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    case
      when c.revoquee_le is not null then 'revoquee'
      when p.statut = 'suspendu' then 'suspendue'
      when p.statut <> 'valide' then 'invalide'
      when f.fin is null or f.fin < (now() at time zone 'Africa/Porto-Novo')::date then 'expiree'
      else 'valide'
    end,
    case when c.revoquee_le is null and p.statut = 'valide' then p.nom end,
    case when c.revoquee_le is null and p.statut = 'valide' then p.prenom end,
    case when c.revoquee_le is null and p.statut = 'valide' then p.matricule end,
    case when c.revoquee_le is null and p.statut = 'valide' then d.nom end,
    case when c.revoquee_le is null and p.statut = 'valide' then f.fin end
  from public.cartes_membre c
  join public.profils p on p.id = c.profil_id
  left join public.departements d on d.id = p.departement_id
  left join lateral (
    select max(a.date_fin) as fin
      from public.adhesions a
     where a.profil_id = p.id
  ) f on true
  where p_code ~ '^[A-HJ-NP-Z2-9]{10}$'
    and c.code_verification = p_code;
$$;

revoke all on function public.verifier_carte_membre(text) from public, anon, authenticated;
grant execute on function public.verifier_carte_membre(text) to anon, authenticated;
