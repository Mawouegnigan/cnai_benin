-- Migration 25 : valeurs d'enum pour les cotisations mensuelles
-- Contenu : type_paiement + 'cotisation' ; action_admin + 'perte_membre_actif'
-- ALTER TYPE ... ADD VALUE reste isole dans sa propre migration : une valeur ajoutee
-- ne peut pas etre utilisee dans la transaction qui l'a creee (les migrations 26 et 27
-- s'en servent).
-- Aucune table, fonction, trigger ni policy modifiee.

alter type public.type_paiement add value if not exists 'cotisation';
alter type public.action_admin add value if not exists 'perte_membre_actif';