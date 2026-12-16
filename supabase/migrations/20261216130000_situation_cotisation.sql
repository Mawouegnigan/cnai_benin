-- Migration 29 : situation de cotisation du membre (calculee, jamais stockee)
-- Contenu : type situation_cotisation, calcul a partir de dates donnees,
--           situation_cotisation_membre (serveur), ma_situation_cotisation (membre connecte),
--           situations_cotisation_admin (admins, membres qu'ils gerent).
-- Mois impayes = mois entiers ecoules apres le dernier mois couvert, sans compter le mois
-- courant (payable jusqu'a sa fin). Seuils lus dans les parametres seuil_retard_mois (2)
-- et seuil_retard_prolonge_mois (6).
-- Un membre sans aucun mois couvert est « sans_cotisation » : aucun retard n'est calcule.
-- Aucune table creee, aucune ecriture, pas de policy RLS.

-- ---------------------------------------------------------------
-- Type
-- ---------------------------------------------------------------
create type public.situation_cotisation as enum (
  'sans_cotisation',
  'a_jour',
  'a_regulariser',
  'en_retard',
  'en_retard_prolonge'
);

-- ---------------------------------------------------------------
-- Calcul a partir de deux dates : dernier mois couvert et mois courant.
-- Ne lit que les parametres. Reservee aux autres fonctions (aucun droit API).
-- 0 impaye = a_jour ; de 1 a seuil_retard_mois - 1 = a_regulariser ;
-- de seuil_retard_mois a seuil_retard_prolonge_mois - 1 = en_retard ;
-- au-dela = en_retard_prolonge.
-- ---------------------------------------------------------------
create function public.calculer_situation_cotisation(p_dernier date, p_mois_courant date)
returns table (mois_impayes integer, situation public.situation_cotisation)
language plpgsql
stable
set search_path = ''
as $$
declare
  v_retard integer;
  v_prolonge integer;
  v_impayes integer;
begin
  if p_mois_courant is null then
    raise exception 'Mois courant invalide' using errcode = '22023';
  end if;

  select (valeur #>> '{}')::integer into v_retard
  from public.parametres where cle = 'seuil_retard_mois';
  select (valeur #>> '{}')::integer into v_prolonge
  from public.parametres where cle = 'seuil_retard_prolonge_mois';

  if v_retard is null or v_retard < 1
     or v_prolonge is null or v_prolonge <= v_retard then
    raise exception 'Parametres de situation invalides' using errcode = '55000';
  end if;

  if p_dernier is null then
    return query select null::integer, 'sans_cotisation'::public.situation_cotisation;
    return;
  end if;

  v_impayes := greatest(
    0,
    ((extract(year from p_mois_courant)::integer * 12 + extract(month from p_mois_courant)::integer)
      - (extract(year from p_dernier)::integer * 12 + extract(month from p_dernier)::integer)) - 1
  );

  return query select
    v_impayes,
    (case
       when v_impayes = 0 then 'a_jour'
       when v_impayes < v_retard then 'a_regulariser'
       when v_impayes < v_prolonge then 'en_retard'
       else 'en_retard_prolonge'
     end)::public.situation_cotisation;
end;
$$;

revoke all on function public.calculer_situation_cotisation(date, date)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------
-- Situation d'un membre, pour le serveur (service_role seul).
-- ---------------------------------------------------------------
create function public.situation_cotisation_membre(p_profil uuid)
returns table (
  dernier_mois_couvert date,
  mois_impayes integer,
  situation public.situation_cotisation
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_dernier date;
  v_calcul record;
begin
  if p_profil is null
     or not exists (select 1 from public.profils where id = p_profil) then
    raise exception 'Membre introuvable' using errcode = 'P0002';
  end if;

  select max(c.mois) into v_dernier
  from public.cotisations c
  where c.profil_id = p_profil;

  select * into v_calcul
  from public.calculer_situation_cotisation(
    v_dernier,
    date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date);

  return query select v_dernier, v_calcul.mois_impayes, v_calcul.situation;
end;
$$;

revoke all on function public.situation_cotisation_membre(uuid)
  from public, anon, authenticated;
grant execute on function public.situation_cotisation_membre(uuid) to service_role;

-- ---------------------------------------------------------------
-- Situation du membre connecte : il ne voit que la sienne.
-- ---------------------------------------------------------------
create function public.ma_situation_cotisation()
returns table (
  dernier_mois_couvert date,
  mois_impayes integer,
  situation public.situation_cotisation
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  return query select * from public.situation_cotisation_membre(auth.uid());
end;
$$;

revoke all on function public.ma_situation_cotisation()
  from public, anon, service_role;
grant execute on function public.ma_situation_cotisation() to authenticated;

-- ---------------------------------------------------------------
-- Situations des membres que l'admin appelant gere (valides ou suspendus).
-- Admin national : tous sauf lui-meme ; admin de departement : les membres de son
-- departement (regle de peut_gerer_profil). Tout autre appelant est refuse.
-- ---------------------------------------------------------------
create function public.situations_cotisation_admin()
returns table (
  profil_id uuid,
  dernier_mois_couvert date,
  mois_impayes integer,
  situation public.situation_cotisation
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_courant date := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;
begin
  if auth.uid() is null
     or not exists (
       select 1
       from public.profils a
       where a.id = auth.uid()
         and a.statut = 'valide'
         and a.role in ('admin_national', 'admin_departement')
     ) then
    raise exception 'Accès refusé.' using errcode = '42501';
  end if;

  return query
  select p.id, d.dernier, s.mois_impayes, s.situation
  from public.profils p
  left join lateral (
    select max(c.mois) as dernier
    from public.cotisations c
    where c.profil_id = p.id
  ) d on true
  cross join lateral public.calculer_situation_cotisation(d.dernier, v_courant) s
  where p.statut in ('valide', 'suspendu')
    and public.peut_gerer_profil(p.id);
end;
$$;

revoke all on function public.situations_cotisation_admin()
  from public, anon, service_role;
grant execute on function public.situations_cotisation_admin() to authenticated;
