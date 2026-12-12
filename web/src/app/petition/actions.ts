"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import type { EtatSignature } from "./constantes";

const MESSAGE_GENERIQUE =
  "La signature n'a pas pu être enregistrée. Veuillez réessayer dans un instant.";
const MESSAGE_DROITS = "Votre profil ne permet pas de signer cette pétition.";
const MESSAGE_FERMEE = "Cette pétition n'est plus ouverte à la signature.";
const MESSAGE_INVALIDE = "Demande invalide. Veuillez recharger la page.";

type ErreurBase = { code?: string };

// L'identifiant vient du navigateur : forme controlee ici, droits controles en base.
function lireIdentifiant(formData: FormData): number | null {
  const brut = formData.get("petition_id");
  if (typeof brut !== "string" || !/^[0-9]{1,5}$/.test(brut)) return null;
  const id = Number(brut);
  return id >= 1 && id <= 32767 ? id : null;
}

function messagePourErreur(erreur: ErreurBase): string {
  switch (erreur.code) {
    case "42501":
      return MESSAGE_DROITS;
    case "P0001":
      return MESSAGE_FERMEE;
    default:
      return MESSAGE_GENERIQUE;
  }
}

// Session du membre, jamais la cle de service : la base verifie l'identite
// (auth.uid()), le statut du profil et l'etat de la petition.
export async function signerPetition(
  _etat: EtatSignature,
  formData: FormData,
): Promise<EtatSignature> {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const id = lireIdentifiant(formData);
  if (id === null) return { erreur: MESSAGE_INVALIDE };

  const { data, error } = await supabase.rpc("signer_petition", {
    p_petition_id: id,
  });
  if (error) {
    const message = messagePourErreur(error);
    if (message === MESSAGE_GENERIQUE) {
      console.error("Erreur inattendue (signature) :", error.code ?? "inconnue");
    }
    return { erreur: message };
  }

  revalidatePath("/petition");
  redirect(data === true ? "/petition?resultat=signee" : "/petition?resultat=deja");
}
