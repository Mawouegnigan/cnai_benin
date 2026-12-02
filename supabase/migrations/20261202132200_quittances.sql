-- Migration 7 : quittances
-- Contenu : compteur annuel, clé de contrôle et validation du numéro,
--           table quittances (copie figée), émission automatique à la confirmation
--           d'un paiement, garde-fous d'immuabilité.
-- Format du numéro : QT-{AAAAMM}-{TYP}-{NNNNNN}-{CC}
--   AAAAMM : année et mois de confirmation (fuseau Africa/Porto-Novo)
--   TYP    : INS (inscription), REN (renouvellement), DON (don)
--   NNNNNN : compteur annuel continu, tous types confondus, sans trou
--   CC     : clé de contrôle modulo 97 (ISO 7064) sur AAAAMM + code du type + NNNNNN
-- Pas de policy RLS ici : les tables restent fermées à l'API (migration RLS ultérieure).

-- ---------------------------------------------------------------
-- Compteur annuel : une ligne par année, verrouillée à chaque émission
-- ---------------------------------------------------------------
create table public.compteurs_quittance (
  annee smallint primary key,
  dernier_numero integer not null default 0
    check (dernier_numero between 0 and 999999)
);

-- ---------------------------------------------------------------
-- Clé de contrôle : 98 - ((N * 100) mod 97), sur 2 chiffres
-- N = AAAAMM || code du type (1 INS, 2 REN, 3 DON) || NNNNNN
-- Le numéro est valide si (N || CC) mod 97 = 1.
-- ---------------------------------------------------------------
create function public.quittance_cle_controle(
  p_aaaamm text,
  p_type public.type_paiement,
  p_sequence integer
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_code integer;
  v_base bigint;
begin
  if p_aaaamm !~ '^[0-9]{6}$' or p_sequence not between 1 and 999999 then
    raise exception 'Paramètres de quittance invalides' using errcode = '22023';
  end if;

  v_code := case p_type
    when 'inscription' then 1
    when 'renouvellement' then 2
    else 3
  end;

  v_base := (p_aaaamm || v_code::text || lpad(p_sequence::text, 6, '0'))::bigint;

  return lpad((98 - ((v_base * 100) % 97))::text, 2, '0');
end;
$$;

-- Validation complète d'un numéro (format, mois, séquence, clé de contrôle).
-- Fonction pure, sans accès aux données : utilisable par la future page de vérification.
create function public.quittance_numero_valide(p_numero text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  m text[];
begin
  m := regexp_match(p_numero, '^QT-([0-9]{6})-(INS|REN|DON)-([0-9]{6})-([0-9]{2})$');
  if m is null then
    return false;
  end if;

  if substr(m[1], 5, 2)::integer not between 1 and 12 or m[3]::integer = 0 then
    return false;
  end if;

  return m[4] = public.quittance_cle_controle(
    m[1],
    case m[2]
      when 'INS' then 'inscription'::public.type_paiement
      when 'REN' then 'renouvellement'::public.type_paiement
      else 'don'::public.type_paiement
    end,
    m[3]::integer
  );
end;
$$;

-- ---------------------------------------------------------------
-- Code de vérification : 10 caractères aléatoires, sans caractères ambigus
-- (alphabet de 32 : A-Z sauf I et O, chiffres 2-9). Source : gen_random_uuid().
-- Les octets 6 et 8 de l'uuid (bits de version) sont écartés.
-- ---------------------------------------------------------------
create function public.quittances_generer_code()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_octets bytea := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_positions constant integer[] := array[0, 1, 2, 3, 4, 5, 9, 10, 11, 12];
  v_code text := '';
  i integer;
begin
  foreach i in array v_positions loop
    v_code := v_code || substr(v_alphabet, (get_byte(v_octets, i) % 32) + 1, 1);
  end loop;
  return v_code;
end;
$$;

revoke all on function public.quittances_generer_code() from public, anon, authenticated;

-- ---------------------------------------------------------------
-- Table quittances : une par paiement confirmé, copie figée à l'émission
-- ---------------------------------------------------------------
create table public.quittances (
  id uuid primary key default gen_random_uuid(),
  paiement_id uuid not null unique references public.paiements (id) on delete restrict,

  numero text not null unique,
  annee smallint not null,
  sequence integer not null check (sequence between 1 and 999999),
  code_verification text not null unique,

  -- copie figée des informations au moment de l'émission
  type public.type_paiement not null,
  montant_fcfa integer not null check (montant_fcfa > 0),
  beneficiaire_nom text not null check (char_length(btrim(beneficiaire_nom)) > 0),
  beneficiaire_email text,
  mode_simulation boolean not null,
  emise_le timestamptz not null,

  -- chemin du PDF dans le bucket privé quittances, posé une seule fois
  pdf_path text,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint quittances_annee_sequence_unique unique (annee, sequence),
  constraint quittances_code_verification_format
    check (code_verification ~ '^[A-HJ-NP-Z2-9]{10}$'),
  constraint quittances_numero_valide
    check (public.quittance_numero_valide(numero)),
  -- le numéro doit correspondre aux colonnes qu'il encode
  constraint quittances_numero_annee_coherent
    check (substring(numero from '^QT-([0-9]{4})')::smallint = annee),
  constraint quittances_numero_sequence_coherent
    check (substring(numero from '^QT-[0-9]{6}-[A-Z]{3}-([0-9]{6})-')::integer = sequence),
  constraint quittances_numero_type_coherent
    check (substring(numero from '^QT-[0-9]{6}-([A-Z]{3})-') = case type
      when 'inscription' then 'INS'
      when 'renouvellement' then 'REN'
      else 'DON'
    end),
  constraint quittances_email_format
    check (beneficiaire_email is null
           or beneficiaire_email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
);

create trigger trg_quittances_updated_at
  before update on public.quittances
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------
-- Garde-fous : insertion cohérente avec le paiement, aucune suppression,
-- aucune modification sauf pdf_path posé une seule fois.
-- Valables pour tout le monde, y compris le propriétaire de la base.
-- ---------------------------------------------------------------
create function public.quittances_garde()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_paiement public.paiements%rowtype;
begin
  if tg_op = 'INSERT' then
    select * into v_paiement
    from public.paiements
    where id = new.paiement_id;

    if v_paiement.statut is distinct from 'confirme' then
      raise exception 'Une quittance exige un paiement confirmé'
        using errcode = '23514';
    end if;

    if v_paiement.type is distinct from new.type
       or v_paiement.montant_fcfa is distinct from new.montant_fcfa then
      raise exception 'La quittance doit reprendre le type et le montant du paiement'
        using errcode = '23514';
    end if;

    return new;
  end if;

  if tg_op = 'DELETE' then
    raise exception 'Une quittance ne se supprime pas'
      using errcode = '23514';
  end if;

  -- UPDATE : seul pdf_path peut changer, de vide à renseigné
  if new.id is distinct from old.id
     or new.paiement_id is distinct from old.paiement_id
     or new.numero is distinct from old.numero
     or new.annee is distinct from old.annee
     or new.sequence is distinct from old.sequence
     or new.code_verification is distinct from old.code_verification
     or new.type is distinct from old.type
     or new.montant_fcfa is distinct from old.montant_fcfa
     or new.beneficiaire_nom is distinct from old.beneficiaire_nom
     or new.beneficiaire_email is distinct from old.beneficiaire_email
     or new.mode_simulation is distinct from old.mode_simulation
     or new.emise_le is distinct from old.emise_le
     or new.created_at is distinct from old.created_at then
    raise exception 'Une quittance émise est immuable (sauf le chemin du PDF)'
      using errcode = '23514';
  end if;

  if old.pdf_path is not null and new.pdf_path is distinct from old.pdf_path then
    raise exception 'Le chemin du PDF ne se modifie pas une fois posé'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

revoke all on function public.quittances_garde() from public, anon, authenticated;

create trigger quittances_00_garde
  before insert or update or delete on public.quittances
  for each row execute function public.quittances_garde();

-- ---------------------------------------------------------------
-- Émission automatique, dans la transaction de confirmation du paiement.
-- L'UPSERT verrouille la ligne du compteur de l'année : deux confirmations
-- simultanées n'obtiennent jamais le même numéro. Si la transaction échoue,
-- le compteur revient en arrière avec elle : aucun trou.
-- ---------------------------------------------------------------
create function public.paiements_emettre_quittance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_local timestamp;
  v_annee smallint;
  v_sequence integer;
  v_aaaamm text;
  v_typ text;
  v_nom text;
  v_email text;
  v_code text;
  v_tentatives integer := 0;
begin
  v_local := new.confirme_le at time zone 'Africa/Porto-Novo';
  v_annee := extract(year from v_local)::smallint;
  v_aaaamm := to_char(v_local, 'YYYYMM');

  insert into public.compteurs_quittance as c (annee, dernier_numero)
  values (v_annee, 1)
  on conflict (annee)
    do update set dernier_numero = c.dernier_numero + 1
  returning c.dernier_numero into v_sequence;

  v_typ := case new.type
    when 'inscription' then 'INS'
    when 'renouvellement' then 'REN'
    else 'DON'
  end;

  if new.profil_id is not null then
    select p.prenom || ' ' || p.nom, p.email
      into v_nom, v_email
    from public.profils p
    where p.id = new.profil_id;
  else
    v_nom := coalesce(nullif(btrim(new.donateur_nom), ''), 'Donateur anonyme');
    v_email := new.donateur_email;
  end if;

  -- collision du code de vérification : quasi impossible, on retente quelques fois
  loop
    v_code := public.quittances_generer_code();
    exit when not exists (
      select 1 from public.quittances q where q.code_verification = v_code
    );
    v_tentatives := v_tentatives + 1;
    if v_tentatives >= 5 then
      raise exception 'Impossible de générer un code de vérification unique'
        using errcode = '55000';
    end if;
  end loop;

  insert into public.quittances (
    paiement_id, numero, annee, sequence, code_verification,
    type, montant_fcfa, beneficiaire_nom, beneficiaire_email,
    mode_simulation, emise_le
  )
  values (
    new.id,
    'QT-' || v_aaaamm || '-' || v_typ || '-' || lpad(v_sequence::text, 6, '0')
      || '-' || public.quittance_cle_controle(v_aaaamm, new.type, v_sequence),
    v_annee, v_sequence, v_code,
    new.type, new.montant_fcfa, v_nom, v_email,
    new.mode_simulation, new.confirme_le
  );

  return new;
end;
$$;

revoke all on function public.paiements_emettre_quittance() from public, anon, authenticated;

create trigger paiements_zz_emettre_quittance
  after update on public.paiements
  for each row
  when (old.statut is distinct from new.statut and new.statut = 'confirme')
  execute function public.paiements_emettre_quittance();

-- ---------------------------------------------------------------
-- Sécurité : RLS activée, aucun accès API tant que les policies n'existent pas
-- ---------------------------------------------------------------
alter table public.compteurs_quittance enable row level security;
alter table public.quittances enable row level security;

revoke all on public.compteurs_quittance, public.quittances from anon, authenticated;