-- Migration 26 : quittances de cotisation (code COT)
-- Contenu : quittance_cle_controle et quittance_numero_valide acceptent le type
--           'cotisation' (code de type 4, suffixe COT), contrainte de coherence du type
--           dans le numero, emission de la quittance pour ce type.
-- Les numeros deja possibles (INS, REN, DON) et leurs cles de controle ne changent pas.
-- Aucune table creee, aucune policy modifiee.

-- ---------------------------------------------------------------
-- Cle de controle : code de type 1 INS, 2 REN, 3 DON, 4 COT
-- ---------------------------------------------------------------
create or replace function public.quittance_cle_controle(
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
    when 'cotisation' then 4
    else 3
  end;

  v_base := (p_aaaamm || v_code::text || lpad(p_sequence::text, 6, '0'))::bigint;

  return lpad((98 - ((v_base * 100) % 97))::text, 2, '0');
end;
$$;

-- ---------------------------------------------------------------
-- Validation complete d'un numero (format, mois, sequence, cle de controle)
-- ---------------------------------------------------------------
create or replace function public.quittance_numero_valide(p_numero text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  m text[];
begin
  m := regexp_match(p_numero, '^QT-([0-9]{6})-(INS|REN|DON|COT)-([0-9]{6})-([0-9]{2})$');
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
      when 'COT' then 'cotisation'::public.type_paiement
      else 'don'::public.type_paiement
    end,
    m[3]::integer
  );
end;
$$;

-- ---------------------------------------------------------------
-- Coherence entre le type de la quittance et le suffixe de son numero
-- ---------------------------------------------------------------
alter table public.quittances drop constraint quittances_numero_type_coherent;

alter table public.quittances
  add constraint quittances_numero_type_coherent
  check (substring(numero from '^QT-[0-9]{6}-([A-Z]{3})-') = case type
    when 'inscription' then 'INS'
    when 'renouvellement' then 'REN'
    when 'cotisation' then 'COT'
    else 'DON'
  end);

-- ---------------------------------------------------------------
-- Emission automatique : meme fonction qu'a la migration 7, avec le suffixe COT
-- ---------------------------------------------------------------
create or replace function public.paiements_emettre_quittance()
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
    when 'cotisation' then 'COT'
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
