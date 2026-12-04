-- Inscription : creation automatique du profil a la creation du compte (auth.users).
-- Le profil n'est cree que si les metadonnees portent inscription = true.
-- Seuls les champs d'identite sont repris : jamais statut, role, matricule, perimetre.
-- Si le profil est refuse, la creation du compte est annulee (meme transaction).

create function public.creer_profil_inscription()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
begin
  if m ->> 'inscription' is distinct from 'true' then
    return new;
  end if;

  insert into public.profils
    (id, nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id)
  values (
    new.id,
    btrim(m ->> 'nom'),
    btrim(m ->> 'prenom'),
    new.email,
    btrim(m ->> 'telephone'),
    btrim(m ->> 'profession'),
    btrim(m ->> 'etablissement'),
    (m ->> 'departement_id')::smallint,
    (m ->> 'commune_id')::smallint
  );

  return new;
end $$;

revoke all on function public.creer_profil_inscription() from public, anon, authenticated;

create trigger auth_users_creer_profil
  after insert on auth.users
  for each row execute function public.creer_profil_inscription();