-- Migration 35 : interrupteur « paiements simules » pour l'envoi des quittances.
-- reserver_envois_quittance recoit un parametre p_avec_simulation. A false, les
-- quittances de paiements simules ne sont pas reservees : leur ligne reste
-- en_attente, intacte (ni en_cours, ni tentative consommee), et partira au
-- rattrapage des que l'envoi des paiements simules est active cote serveur.

drop function public.reserver_envois_quittance(text, integer);

create function public.reserver_envois_quittance(
  p_reference text default null,
  p_limite integer default 25,
  p_avec_simulation boolean default true
)
returns table (
  quittance_id uuid,
  numero text,
  annee smallint,
  sequence integer,
  code_verification text,
  type public.type_paiement,
  montant_fcfa integer,
  beneficiaire_nom text,
  beneficiaire_email text,
  mode_simulation boolean,
  emise_le timestamptz,
  tentatives integer
)
language sql
security definer
set search_path = ''
as $$
  with choisies as (
    select e.quittance_id
    from public.quittance_envois e
    join public.quittances q on q.id = e.quittance_id
    join public.paiements p on p.id = q.paiement_id
    where (p_reference is null or p.reference_fedapay = p_reference)
      and (coalesce(p_avec_simulation, true) or not q.mode_simulation)
      and (
        e.statut = 'en_attente'
        or (e.statut = 'echoue' and e.tentatives < 5)
        or (e.statut = 'en_cours' and e.reserve_le < now() - interval '15 minutes')
      )
    order by e.created_at
    limit least(greatest(coalesce(p_limite, 25), 1), 100)
    for update of e skip locked
  ),
  maj as (
    update public.quittance_envois e
       set statut = 'en_cours',
           tentatives = e.tentatives + 1,
           reserve_le = now()
      from choisies c
     where e.quittance_id = c.quittance_id
    returning e.quittance_id, e.tentatives
  )
  select q.id, q.numero, q.annee, q.sequence, q.code_verification,
         q.type, q.montant_fcfa, q.beneficiaire_nom, q.beneficiaire_email,
         q.mode_simulation, q.emise_le, m.tentatives
  from maj m
  join public.quittances q on q.id = m.quittance_id
  order by q.emise_le;
$$;

revoke all on function public.reserver_envois_quittance(text, integer, boolean)
  from public, anon, authenticated;
grant execute on function public.reserver_envois_quittance(text, integer, boolean) to service_role;
