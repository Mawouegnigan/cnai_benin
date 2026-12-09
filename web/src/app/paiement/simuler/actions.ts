"use server";

import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import {
  confirmerPaiement,
  creerPaiementInscription,
  ErreurPaiementService,
} from "@/lib/supabase/service";
import type { EtatPaiement } from "../constantes";

const MESSAGE_GENERIQUE =
  "La simulation n'a pas pu aboutir. Veuillez réessayer dans un instant.";
const MESSAGE_REEL =
  "Ce paiement n'est pas un paiement de test : il ne peut pas être simulé.";

type Client = Awaited<ReturnType<typeof creerClientServeur>>;

// Le code SQLSTATE vient de la base ; le message brut n'est jamais montre.
function messagePourCode(code: string | null): string {
  switch (code) {
    case "23514":
      return "Ce paiement ne peut plus être confirmé. Actualisez la page.";
    case "P0002":
      return "Paiement introuvable. Actualisez la page.";
    default:
      return MESSAGE_GENERIQUE;
  }
}

function lirePaiementEnAttente(supabase: Client, profilId: string) {
  return supabase
    .from("paiements")
    .select("montant_fcfa, mode_simulation")
    .eq("profil_id", profilId)
    .eq("type", "inscription")
    .eq("statut", "en_attente")
    .maybeSingle();
}

// Aucun argument ne vient du navigateur : identite = session serveur,
// montant = valeur du paiement en base, jamais une valeur saisie.
export async function simuler(): Promise<EtatPaiement> {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const { data: profil, error: erreurProfil } = await supabase
    .from("profils")
    .select("statut")
    .eq("id", user.id)
    .maybeSingle();
  if (erreurProfil || !profil) return { erreur: MESSAGE_GENERIQUE };
  if (profil.statut === "rejete" || profil.statut === "suspendu") {
    return { erreur: "Votre profil ne permet pas d'effectuer ce paiement." };
  }

  const avant = await lirePaiementEnAttente(supabase, user.id);
  if (avant.error) return { erreur: MESSAGE_GENERIQUE };
  if (!avant.data) return { erreur: "Aucun paiement en cours à confirmer." };
  if (!avant.data.mode_simulation) return { erreur: MESSAGE_REEL };

  try {
    // Renvoie la reference du paiement recent, sans en creer un second.
    const reference = await creerPaiementInscription(user.id);
    const apres = await lirePaiementEnAttente(supabase, user.id);
    if (apres.error || !apres.data) return { erreur: MESSAGE_GENERIQUE };
    if (!apres.data.mode_simulation) return { erreur: MESSAGE_REEL };
    await confirmerPaiement(reference, apres.data.montant_fcfa, "XOF");
  } catch (e) {
    if (e instanceof ErreurPaiementService) {
      return { erreur: messagePourCode(e.code) };
    }
    console.error("Erreur inattendue (simulation du paiement) :", e instanceof Error ? e.message : "inconnue");
    return { erreur: MESSAGE_GENERIQUE };
  }

  redirect("/paiement/chargement");
}