-- Migration 30 : renouvellement de la carte et perte de la qualite de membre actif (art. 59)
-- Contenu :
--   1. journal_profils : ecrit perte_membre_actif quand la suspension vient du constat
--   2. constater_pertes_membre_actif : suspend les membres a perte_membre_actif_mois impayes
--      (jamais les « sans_cotisation », jamais le dernier administrateur national actif)
--   3. reactivation refusee apres une perte de qualite tant qu'un mois reste impaye
--   4. renouveler_adhesion : renouvellement gratuit par le membre a jour
--   5. tache planifiee pg_cron, chaque nuit

-- ---------------------------------------------------------------
-- 1. Journal : meme fonction qu'a la migration 4, avec le motif de suspension.
--    Le motif est pose par le constat, dans sa transaction.
-- ---------------------------------------------------------------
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
        when 'suspendu' then
          case when current_setting('app.motif_suspension', true) = 'perte_membre_actif'
               then 'perte_membre_actif' else 'suspension' end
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

-- ---------------------------------------------------------------
-- 2. Constat des pertes de qualite. Aucun droit API : tache planifiee et proprietaire.
--    Les administrateurs nationaux sont traites en dernier, celui qui a paye le plus
--    recemment en dernier : c'est lui qui est epargne s'ils sont tous en defaut.
-- ---------------------------------------------------------------
create function public.constater_pertes_membre_actif()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_courant date := date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date;
  v_seuil integer;
  v_nb integer := 0;
  m record;
begin
  select (valeur #>> '{}')::integer into v_seuil
  from public.parametres where cle = 'perte_membre_actif_mois';

  if v_seuil is null or v_seuil < 1 then
    raise exception 'Parametre de perte de qualite invalide' using errcode = '55000';
  end if;

  for m in
    select p.id, p.role, d.dernier
    from public.profils p
    cross join lateral (
      select max(c.mois) as dernier
      from public.cotisations c
      where c.profil_id = p.id
    ) d
    where p.statut = 'valide' and d.dernier is not null
    order by (p.role = 'admin_national'), d.dernier, p.id
    for update of p
  loop
    continue when (select s.mois_impayes
                   from public.calculer_situation_cotisation(m.dernier, v_courant) s) < v_seuil;

    continue when m.role = 'admin_national' and not exists (
      select 1 from public.profils a
      where a.role = 'admin_national' and a.statut = 'valide' and a.id <> m.id
    );

    perform set_config('app.motif_suspension', 'perte_membre_actif', true);
    update public.profils set statut = 'suspendu' where id = m.id;
    perform set_config('app.motif_suspension', '', true);
    v_nb := v_nb + 1;
  end loop;

  return v_nb;
end;
$$;

revoke all on function public.constater_pertes_membre_actif()
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------
-- 3. Reactivation. La fonction d'aide repond vrai si la derniere suspension est une
--    perte de qualite et qu'il reste au moins un mois impaye.
-- ---------------------------------------------------------------
create function public.arrieres_bloquent_reactivation(p_profil uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_action public.action_admin;
begin
  if auth.uid() is distinct from p_profil and not public.peut_gerer_profil(p_profil) then
    raise exception 'Accès refusé.' using errcode = '42501';
  end if;

  select j.action into v_action
  from public.journal_admin j
  where j.cible_profil_id = p_profil
    and j.action in ('suspension', 'perte_membre_actif')
  order by j.created_at desc
  limit 1;

  if v_action is distinct from 'perte_membre_actif' then
    return false;
  end if;

  return coalesce((
    select s.mois_impayes
    from public.calculer_situation_cotisation(
      (select max(c.mois) from public.cotisations c where c.profil_id = p_profil),
      date_trunc('month', now() at time zone 'Africa/Porto-Novo')::date) s
  ), 0) > 0;
end;
$$;

revoke all on function public.arrieres_bloquent_reactivation(uuid)
  from public, anon, service_role;
grant execute on function public.arrieres_bloquent_reactivation(uuid) to authenticated;

-- Garde SECURITY INVOKER, comme les autres : roles API seulement.
create function public.profils_exiger_arrieres()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;

  if public.arrieres_bloquent_reactivation(new.id) then
    raise exception 'Réactivation impossible : des cotisations restent impayées.'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

revoke all on function public.profils_exiger_arrieres() from public, anon, authenticated;

create trigger profils_10_exiger_arrieres
  before update on public.profils
  for each row
  when (old.statut = 'suspendu' and new.statut = 'valide')
  execute function public.profils_exiger_arrieres();

-- ---------------------------------------------------------------
-- 4. Renouvellement de la carte par le membre connecte.
--    Gratuit, sans paiement. Ouvert delai_renouvellement_jours avant l'echeance.
-- ---------------------------------------------------------------
create function public.renouveler_adhesion()
returns table (adhesion_id uuid, debut date, fin date)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_statut text;
  v_aujourdhui date := (now() at time zone 'Africa/Porto-Novo')::date;
  v_dernier date;
  v_impayes integer;
  v_fin date;
  v_delai integer;
  v_debut date;
  v_id uuid;
  v_nouvelle_fin date;
begin
  if v_uid is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  -- Verrou : deux demandes simultanees passent l'une apres l'autre
  select p.statut::text into v_statut
  from public.profils p where p.id = v_uid for update;

  if v_statut is distinct from 'valide' then
    raise exception 'Renouvellement réservé aux membres validés.' using errcode = '42501';
  end if;

  select max(c.mois) into v_dernier
  from public.cotisations c where c.profil_id = v_uid;

  select s.mois_impayes into v_impayes
  from public.calculer_situation_cotisation(
    v_dernier, date_trunc('month', v_aujourdhui)::date) s;

  if v_impayes is null or v_impayes > 0 then
    raise exception 'Renouvellement impossible : cotisations non à jour.'
      using errcode = '23514';
  end if;

  select max(a.date_fin) into v_fin
  from public.adhesions a where a.profil_id = v_uid;

  if v_fin is null then
    raise exception 'Aucune carte à renouveler.' using errcode = 'P0002';
  end if;

  select (valeur #>> '{}')::integer into v_delai
  from public.parametres where cle = 'delai_renouvellement_jours';

  if v_delai is null or v_delai < 0 then
    raise exception 'Parametre de renouvellement invalide' using errcode = '55000';
  end if;

  if v_aujourdhui < v_fin - v_delai then
    raise exception 'Renouvellement pas encore ouvert.' using errcode = '23514';
  end if;

  v_debut := case when v_aujourdhui <= v_fin then v_fin else v_aujourdhui end;

  -- date_fin est recalculee par trg_adhesions_calculer_fin
  insert into public.adhesions as a (profil_id, type, date_debut, montant_fcfa)
  values (v_uid, 'renouvellement', v_debut, 0)
  returning a.id, a.date_fin into v_id, v_nouvelle_fin;

  return query select v_id, v_debut, v_nouvelle_fin;
end;
$$;

revoke all on function public.renouveler_adhesion() from public, anon, service_role;
grant execute on function public.renouveler_adhesion() to authenticated;

-- ---------------------------------------------------------------
-- 5. Tache planifiee : chaque nuit a 01 h UTC (02 h au Benin)
-- ---------------------------------------------------------------
create extension if not exists pg_cron with schema pg_catalog;

select cron.schedule(
  'constater-pertes-membre-actif',
  '0 1 * * *',
  'select public.constater_pertes_membre_actif()'
);
