"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import type { EtatDecision } from "./constantes";

const MESSAGE_GENERIQUE =
  "L'opération n'a pas pu être effectuée. Veuillez réessayer dans un instant.";
const MESSAGE_NATIONAL =
  "Seul l'administrateur national peut valider ou rejeter une inscription.";
const MESSAGE_DEJA_TRAITE =
  "Cette inscription a déjà été traitée, ou elle n'est pas dans votre périmètre.";
const MESSAGE_INVALIDE = "Demande invalide. Veuillez recharger la page.";

// La base n'impose aucun plafond au motif : la limite est posee ici.
const MOTIF_MIN = 5;
const MOTIF_MAX = 500;
const FORMAT_UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type ErreurBase = { code?: string; message?: string };

// L'identifiant vient du navigateur : forme controlee, droits controles en base.
function lireIdentifiant(formData: FormData): string | null {
  const brut = formData.get("profil_id");
  return typeof brut === "string" && FORMAT_UUID.test(brut) ? brut : null;
}

// 23514 n'a pas le meme sens selon l'action : un message par action.
function messagePourValidation(erreur: ErreurBase): string {
  switch (erreur.code) {
    case "42501":
      return MESSAGE_NATIONAL;
    case "23514":
      return "Validation impossible : aucun paiement d'inscription confirmé.";
    case "23505":
      return erreur.message?.includes("adhesions_une_par_annee")
        ? "Validation impossible : une adhésion existe déjà pour cette année."
        : MESSAGE_GENERIQUE;
    default:
      return MESSAGE_GENERIQUE;
  }
}

function messagePourRejet(erreur: ErreurBase): string {
  switch (erreur.code) {
    case "42501":
      return MESSAGE_NATIONAL;
    case "23514":
      return "Rejet refusé : un motif est obligatoire.";
    default:
      return MESSAGE_GENERIQUE;
  }
}

async function ouvrirSessionAdmin() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");
  return supabase;
}

// Session de l'admin, jamais la cle de service : la base applique ses gardes,
// pose valide_par, cree l'adhesion et ecrit le journal.
export async function validerInscription(
  _etat: EtatDecision,
  formData: FormData,
): Promise<EtatDecision> {
  const supabase = await ouvrirSessionAdmin();
  const id = lireIdentifiant(formData);
  if (!id) return { erreur: MESSAGE_INVALIDE };

  const { data, error } = await supabase
    .from("profils")
    .update({ statut: "valide" })
    .eq("id", id)
    .eq("statut", "en_attente")
    .select("id");

  if (error) {
    const message = messagePourValidation(error);
    if (message === MESSAGE_GENERIQUE) {
      console.error("Erreur inattendue (validation) :", error.code ?? "inconnue");
    }
    return { erreur: message };
  }
  if (!data || data.length === 0) return { erreur: MESSAGE_DEJA_TRAITE };

  revalidatePath("/admin/inscriptions");
  redirect("/admin/inscriptions?resultat=valide");
}

export async function rejeterInscription(
  _etat: EtatDecision,
  formData: FormData,
): Promise<EtatDecision> {
  const supabase = await ouvrirSessionAdmin();
  const id = lireIdentifiant(formData);
  if (!id) return { erreur: MESSAGE_INVALIDE };

  const brut = formData.get("motif");
  const motif = typeof brut === "string" ? brut.trim() : "";
  if (motif.length < MOTIF_MIN) {
    return {
      erreur: `Le motif du rejet est obligatoire (${MOTIF_MIN} caractères au minimum).`,
    };
  }
  if (motif.length > MOTIF_MAX) {
    return {
      erreur: `Le motif du rejet est trop long (${MOTIF_MAX} caractères au maximum).`,
    };
  }

  const { data, error } = await supabase
    .from("profils")
    .update({ statut: "rejete", motif_rejet: motif })
    .eq("id", id)
    .eq("statut", "en_attente")
    .select("id");

  if (error) {
    const message = messagePourRejet(error);
    if (message === MESSAGE_GENERIQUE) {
      console.error("Erreur inattendue (rejet) :", error.code ?? "inconnue");
    }
    return { erreur: message };
  }
  if (!data || data.length === 0) return { erreur: MESSAGE_DEJA_TRAITE };

  revalidatePath("/admin/inscriptions");
  redirect("/admin/inscriptions?resultat=rejete");
}
