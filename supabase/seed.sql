-- seed.sql : données de référence de CNAI-Bénin
-- Rejoué automatiquement par "npx supabase db reset" (base locale uniquement).

-- ---------------------------------------------------------------
-- 12 départements (code à 3 lettres utilisé dans le matricule)
-- ---------------------------------------------------------------
insert into public.departements (code, nom) values
  ('ALI', 'Alibori'),
  ('ATA', 'Atacora'),
  ('ATL', 'Atlantique'),
  ('BOR', 'Borgou'),
  ('COL', 'Collines'),
  ('COU', 'Couffo'),
  ('DON', 'Donga'),
  ('LIT', 'Littoral'),
  ('MON', 'Mono'),
  ('OUE', 'Ouémé'),
  ('PLA', 'Plateau'),
  ('ZOU', 'Zou');

-- ---------------------------------------------------------------
-- 77 communes
-- ---------------------------------------------------------------
insert into public.communes (departement_id, nom)
select d.id, c.nom
from (values
  ('ALI', 'Banikoara'), ('ALI', 'Gogounou'), ('ALI', 'Kandi'),
  ('ALI', 'Karimama'), ('ALI', 'Malanville'), ('ALI', 'Ségbana'),

  ('ATA', 'Boukoumbé'), ('ATA', 'Cobly'), ('ATA', 'Kérou'),
  ('ATA', 'Kouandé'), ('ATA', 'Matéri'), ('ATA', 'Natitingou'),
  ('ATA', 'Péhunco'), ('ATA', 'Tanguiéta'), ('ATA', 'Toucountouna'),

  ('ATL', 'Abomey-Calavi'), ('ATL', 'Allada'), ('ATL', 'Kpomassè'),
  ('ATL', 'Ouidah'), ('ATL', 'Sô-Ava'), ('ATL', 'Toffo'),
  ('ATL', 'Tori-Bossito'), ('ATL', 'Zè'),

  ('BOR', 'Bembèrèkè'), ('BOR', 'Kalalé'), ('BOR', 'N''Dali'),
  ('BOR', 'Nikki'), ('BOR', 'Parakou'), ('BOR', 'Pèrèrè'),
  ('BOR', 'Sinendé'), ('BOR', 'Tchaourou'),

  ('COL', 'Bantè'), ('COL', 'Dassa-Zoumè'), ('COL', 'Glazoué'),
  ('COL', 'Ouèssè'), ('COL', 'Savalou'), ('COL', 'Savè'),

  ('COU', 'Aplahoué'), ('COU', 'Djakotomey'), ('COU', 'Dogbo'),
  ('COU', 'Klouékanmè'), ('COU', 'Lalo'), ('COU', 'Toviklin'),

  ('DON', 'Bassila'), ('DON', 'Copargo'), ('DON', 'Djougou'),
  ('DON', 'Ouaké'),

  ('LIT', 'Cotonou'),

  ('MON', 'Athiémé'), ('MON', 'Bopa'), ('MON', 'Comè'),
  ('MON', 'Grand-Popo'), ('MON', 'Houéyogbé'), ('MON', 'Lokossa'),

  ('OUE', 'Adjarra'), ('OUE', 'Adjohoun'), ('OUE', 'Aguégués'),
  ('OUE', 'Akpro-Missérété'), ('OUE', 'Avrankou'), ('OUE', 'Bonou'),
  ('OUE', 'Dangbo'), ('OUE', 'Porto-Novo'), ('OUE', 'Sèmè-Podji'),

  ('PLA', 'Adja-Ouèrè'), ('PLA', 'Ifangni'), ('PLA', 'Kétou'),
  ('PLA', 'Pobè'), ('PLA', 'Sakété'),

  ('ZOU', 'Abomey'), ('ZOU', 'Agbangnizoun'), ('ZOU', 'Bohicon'),
  ('ZOU', 'Covè'), ('ZOU', 'Djidja'), ('ZOU', 'Ouinhi'),
  ('ZOU', 'Za-Kpota'), ('ZOU', 'Zagnanado'), ('ZOU', 'Zogbodomey')
) as c(code, nom)
join public.departements d on d.code = c.code;

-- ---------------------------------------------------------------
-- Postes de bureau : liste PROVISOIRE, à remplacer par celle du client
-- Seul le Président confère un pouvoir (admin_national / admin_departement)
-- ---------------------------------------------------------------
insert into public.postes (libelle, ordre, confere_pouvoir) values
  ('Président', 1, true),
  ('Vice-Président', 2, false),
  ('Secrétaire Général', 3, false),
  ('Secrétaire Général Adjoint', 4, false),
  ('Trésorier Général', 5, false),
  ('Trésorier Général Adjoint', 6, false),
  ('Chargé de l''Organisation', 7, false),
  ('Chargé de la Communication', 8, false),
  ('Commissaire aux Comptes', 9, false),
  ('Conseiller', 10, false);

-- ---------------------------------------------------------------
-- Paramètres de l'application (aucun secret ici)
-- ---------------------------------------------------------------
insert into public.parametres (cle, valeur, description) values
  ('montant_inscription_fcfa', '2000', 'Montant de l''inscription, en FCFA'),
  ('duree_adhesion_mois', '12', 'Durée d''une adhésion avant renouvellement'),
  ('petition_obligatoire_inscription', 'true', 'La signature de la pétition est exigée à l''inscription'),
  ('paiement_mode_simulation', 'true', 'Paiement simulé : passer à false pour activer FedaPay en production');