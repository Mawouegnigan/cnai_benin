-- Migration 34 : envoi par e-mail des quittances (suivi des envois).
-- Le trigger d'emission des quittances n'est pas modifie. Un second trigger
-- cree simplement une ligne de suivi ; l'envoi lui-meme se fait cote serveur
-- (Next.js + Brevo), jamais depuis la base.

-- ---------------------------------------------------------------
-- Table de suivi : une ligne par quittance
-- ---------------------------------------------------------------
create table public.quittance_envois (
  quittance_id uuid primary key references public.quittances (id) on delete restrict,

  statut text not null default 'en_attente'
    check (statut in ('en_attente', 'en_cours', 'envoye', 'echoue', 'sans_email', 'ignore')),
  tentatives integer not null default 0 check (tentatives >= 0),
  derniere_erreur text check (derniere_erreur is null or char_length(derniere_erreur) <= 500),
  reserve_le timestamptz,
  envoye_le timestamptz,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint quittance_envois_envoye_coherent
    check ((statut = 'envoye') = (envoye_le is not null))
);

comment on table public.quittance_envois is
  'Suivi de l''envoi par e-mail des quittances. Acces reserve au serveur (fonctions service_role).';

create trigger trg_quittance_envois_updated_at
  before update on public.quittance_envois
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- Les quittances deja emises ne sont jamais envoyees (quittances de test)
-- ---------------------------------------------------------------
insert into public.quittance_envois (quittance_id, statut)
select q.id, 'ignore'
from public.quittances q
on conflict (quittance_id) do nothing;

-- ---------------------------------------------------------------
-- Creation de la ligne de suivi a l'emission d'une quittance
-- (pure ecriture en base, aucun appel reseau)
-- ---------------------------------------------------------------
create or replace function public.quittances_creer_envoi()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.quittance_envois (quittance_id, statut)
  values (
    new.id,
    case when new.beneficiaire_email is null then 'sans_email' else 'en_attente' end
  );
  return new;
end;
$$;

revoke all on function public.quittances_creer_envoi() from public, anon, authenticated;

create trigger quittances_zz_creer_envoi
  after insert on public.quittances
  for each row execute function public.quittances_creer_envoi();

-- ---------------------------------------------------------------
-- Securite : RLS activee, aucun acces direct pour aucun role de l'API
-- ---------------------------------------------------------------
alter table public.quittance_envois enable row level security;
revoke all on public.quittance_envois from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------
-- Reservation des envois a faire
--   p_reference : reference du paiement (envoi immediat), ou null (rattrapage)
--   p_limite    : nombre maximum de lignes reservees (1 a 100)
-- Prend les lignes en_attente, echoue (moins de 5 tentatives) ou en_cours
-- depuis plus de 15 minutes (reprise apres plantage). Un envoi deja reserve
-- par un autre appel est ignore (skip locked).
-- ---------------------------------------------------------------
create or replace function public.reserver_envois_quittance(
  p_reference text default null,
  p_limite integer default 25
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

revoke all on function public.reserver_envois_quittance(text, integer)
  from public, anon, authenticated;
grant execute on function public.reserver_envois_quittance(text, integer) to service_role;

-- ---------------------------------------------------------------
-- Fin d'un envoi : envoye (succes) ou echoue (avec le motif)
-- Renvoie false si la ligne n'etait pas en_cours.
-- ---------------------------------------------------------------
create or replace function public.terminer_envoi_quittance(
  p_quittance_id uuid,
  p_succes boolean,
  p_erreur text default null
)
returns boolean
language sql
security definer
set search_path = ''
as $$
  with maj as (
    update public.quittance_envois e
       set statut = case when p_succes then 'envoye' else 'echoue' end,
           envoye_le = case when p_succes then now() else null end,
           derniere_erreur = case
             when p_succes then null
             else left(coalesce(nullif(btrim(p_erreur), ''), 'erreur inconnue'), 500)
           end
     where e.quittance_id = p_quittance_id
       and e.statut = 'en_cours'
    returning 1
  )
  select exists (select 1 from maj);
$$;

revoke all on function public.terminer_envoi_quittance(uuid, boolean, text)
  from public, anon, authenticated;
grant execute on function public.terminer_envoi_quittance(uuid, boolean, text) to service_role;
