"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { deposerPhoto, verifierPhoto } from "@/lib/photo";
import { creerClientServeur } from "@/lib/supabase/serveur";

export type EtatRenouvellement = { erreur: string | null };
export type EtatPhoto = { erreur: string | null; succes: boolean };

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

const MESSAGE_PHOTO_ECHEC =
  "La photo n'a pas pu être enregistrée. Veuillez réessayer dans un instant.";

// Aucune valeur d'identite ne vient du navigateur : le membre est celui de la
// session, et l'ancien chemin de la photo est lu en base. Le type reel et la
// taille (2 Mo) sont verifies sur les octets du fichier (lib/photo.ts).
export async function changerPhoto(
  _etat: EtatPhoto,
  formData: FormData,
): Promise<EtatPhoto> {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const fichier = formData.get("photo");
  if (!(fichier instanceof File) || fichier.size === 0) {
    return { erreur: "Choisissez d'abord une photo.", succes: false };
  }
  const verification = await verifierPhoto(fichier);
  if (!verification.ok) return { erreur: verification.erreur, succes: false };

  const { data: profil, error } = await supabase
    .from("profils")
    .select("statut, photo_path")
    .eq("id", user.id)
    .maybeSingle();
  if (error || !profil) return { erreur: MESSAGE_PHOTO_ECHEC, succes: false };
  if (profil.statut !== "valide") redirect("/attente");

  const ok = await deposerPhoto(supabase, user.id, verification.photo, profil.photo_path);
  if (!ok) return { erreur: MESSAGE_PHOTO_ECHEC, succes: false };

  revalidatePath("/espace");
  return { erreur: null, succes: true };
}
