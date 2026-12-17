"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";

export type EtatRenouvellement = { erreur: string | null };

const MESSAGE_GENERIQUE =
  "Le renouvellement n'a pas pu aboutir. Veuillez réessayer dans un instant.";

// Le code SQLSTATE vient de la base ; le message brut n'est jamais montre.
function messagePourCode(code: string | undefined): string {
  switch (code) {
    case "42501":
      return "Le renouvellement est réservé aux membres validés. Reconnectez-vous puis réessayez.";
    case "23514":
      return "Renouvellement impossible pour le moment : cotisations non à jour, ou délai de renouvellement pas encore ouvert.";
    case "P0002":
      return "Aucune carte à renouveler.";
    default:
      return MESSAGE_GENERIQUE;
  }
}

// Aucune valeur ne vient du navigateur : identite = session serveur,
// regles (30 jours, impayes, statut) = fonction SQL renouveler_adhesion.
export async function renouvelerCarte(): Promise<EtatRenouvellement> {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const { error } = await supabase.rpc("renouveler_adhesion");
  if (error) {
    console.error("Renouvellement : erreur", error.code);
    return { erreur: messagePourCode(error.code) };
  }

  revalidatePath("/espace");
  revalidatePath("/espace/cotisation");
  return { erreur: null };
}
