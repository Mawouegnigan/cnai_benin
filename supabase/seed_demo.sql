-- Donnees de demonstration (fictives). A lancer a la main ; un db reset les efface.
begin;

insert into public.annonces (texte, lien, ordre, active) values
  ('[Démo] Informations officielles CNAI-Bénin : actualités, formations et opportunités', null, 1, true),
  ('[Démo] Signez la pétition du Creuset', '/petition', 2, true),
  ('[Démo] Les inscriptions sont ouvertes dans les douze départements', null, 3, true);

insert into public.actualites (rubrique, type_media, titre, contenu, video_url, publiee) values
  ('actualite', 'texte', '[Démo] Lancement de la nouvelle plateforme', 'Texte fictif de démonstration.', null, true),
  ('actualite', 'texte', '[Démo] Réunion du bureau national', 'Texte fictif de démonstration.', null, true),
  ('actualite', 'texte', '[Démo] Session de formation à Cotonou', 'Texte fictif de démonstration.', null, true),
  ('actualite', 'video', '[Démo] Présentation en vidéo', 'Vidéo fictive de démonstration.', 'https://www.youtube.com/watch?v=demo0000000', true);

commit;