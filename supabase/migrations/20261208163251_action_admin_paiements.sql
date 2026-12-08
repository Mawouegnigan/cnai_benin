-- Migration 18 : valeurs d'action_admin pour le journal des paiements
-- ALTER TYPE ... ADD VALUE reste isole dans cette migration (usage en migration 20)

alter type public.action_admin add value if not exists 'paiement_confirme';
alter type public.action_admin add value if not exists 'paiement_expire';
alter type public.action_admin add value if not exists 'paiement_confirmation_tardive';