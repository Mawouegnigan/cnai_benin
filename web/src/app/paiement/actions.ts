"use server";

import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import {
  creerPaiementInscription,
  ErreurPaiementService,
} from "@/lib/supabase/service";
import type { EtatPaiement } from "./constantes";

const MESSAGE_GENERIQUE =
  "Le paiement n'a pas pu être initialisé. Veuillez réessayer dans un instant.";

// Le code SQLSTATE vient de la base ; le message brut n'est jamais montre.
function messagePourCode(code: string | null): string {
  switch (code) {
    case "23514":
      return "Votre inscription est déjà confirmée, ou un autre paiement est en cours. Consultez le statut de votre carte.";
    case "P0002":
      return "Votre profil est introuvable. Veuillez vous reconnecter.";
    default:
      return MESSAGE_GENERIQUE;
  }
}

// Aucun montant ni identifiant ne vient du navigateur : l'identite est la
// session serveur, le montant est lu en base par la fonction SQL.
export async function payer(): Promise<EtatPaiement> {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  try {
    await creerPaiementInscription(user.id);
  } catch (e) {
    if (e instanceof ErreurPaiementService) {
      return { erreur: messagePourCode(e.code) };
    }
    console.error("Erreur inattendue (creation du paiement) :", e instanceof Error ? e.message : "inconnue");
    return { erreur: MESSAGE_GENERIQUE };
  }

  redirect("/paiement");
}