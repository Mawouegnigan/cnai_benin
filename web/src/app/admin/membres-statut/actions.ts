"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import type { EtatStatut } from "./constantes";

const MESSAGE_GENERIQUE =
  "L'opération n'a pas pu être effectuée. Veuillez réessayer dans un instant.";
const MESSAGE_NATIONAL =
  "Seul l'administrateur national peut suspendre ou réactiver un membre.";
const MESSAGE_DROITS = "Vous n'avez pas le droit de modifier ce membre.";
const MESSAGE_INVALIDE = "Demande invalide. Veuillez recharger la page.";
const MESSAGE_DEJA_TRAITE =
  "Le statut de ce membre a déjà changé, ou il n'est pas dans votre périmètre.";

// La base impose aussi 5 a 500 caracteres (contrainte et garde) : la limite est posee ici
// pour afficher un message clair avant l'appel.
const MOTIF_MIN = 5;
const MOTIF_MAX = 500;
const FORMAT_UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type ErreurBase = { code?: string; message?: string };
type Statut = "valide" | "suspendu";

// L'identifiant vient du navigateur : forme controlee, droits controles en base.
function lireIdentifiant(formData: FormData): string | null {
  const brut = formData.get("profil_id");
  return typeof brut === "string" && FORMAT_UUID.test(brut) ? brut : null;
}

function lireMotif(formData: FormData): { motif: string } | { erreur: string } {
  const brut = formData.get("motif");
  const motif = typeof brut === "string" ? brut.trim() : "";
  if (motif.length < MOTIF_MIN) {
    return {
      erreur: `Le motif de la suspension est obligatoire (${MOTIF_MIN} caractères au minimum).`,
    };
  }
  if (motif.length > MOTIF_MAX) {
    return {
      erreur: `Le motif de la suspension est trop long (${MOTIF_MAX} caractères au maximum).`,
    };
  }
  return { motif };
}

// 42501 : la base reserve desormais la suspension a l'administrateur national.
// 23514 : motif refuse, ou transition impossible (statut deja change).
function messagePourSuspension(erreur: ErreurBase): string {
  switch (erreur.code) {
    case "42501":
      return MESSAGE_NATIONAL;
    case "23514":
      return erreur.message?.includes("motif")
        ? `Suspension refusée : un motif de ${MOTIF_MIN} à ${MOTIF_MAX} caractères est obligatoire.`
        : MESSAGE_DEJA_TRAITE;
    default:
      return MESSAGE_GENERIQUE;
  }
}

// 23514 a deux sens : arrieres (trigger profils_10_exiger_arrieres) ou
// transition non autorisee. Le message de la base les distingue ; il n'est
// jamais affiche tel quel.
function messagePourReactivation(erreur: ErreurBase): string {
  switch (erreur.code) {
    case "42501":
      return MESSAGE_DROITS;
    case "23514":
      return erreur.message?.includes("impay")
        ? "Réactivation impossible : des cotisations restent impayées. Le membre doit d'abord les régler."
        : MESSAGE_DEJA_TRAITE;
    default:
      return MESSAGE_GENERIQUE;
  }
}

// Session de l'admin, jamais la cle de service : la base applique ses gardes
// (transitions autorisees, droit de gestion, motif, arrieres) et ecrit le journal.
async function changerStatut(
  formData: FormData,
  ancien: Statut,
  nouveau: Statut,
  resultat: "suspendu" | "reactive",
  traduire: (erreur: ErreurBase) => string,
  nomAction: string,
): Promise<EtatStatut> {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const id = lireIdentifiant(formData);
  if (!id || id === user.id) return { erreur: MESSAGE_INVALIDE };

  const { data: moi, error: erreurMoi } = await supabase
    .from("profils")
    .select("role")
    .eq("id", user.id)
    .maybeSingle();
  if (erreurMoi || !moi) return { erreur: MESSAGE_GENERIQUE };
  if (moi.role !== "admin_national") return { erreur: MESSAGE_NATIONAL };

  let modification: { statut: Statut; motif_suspension?: string } = {
    statut: nouveau,
  };
  if (nouveau === "suspendu") {
    const lu = lireMotif(formData);
    if ("erreur" in lu) return { erreur: lu.erreur };
    modification = { statut: nouveau, motif_suspension: lu.motif };
  }

  const { data, error } = await supabase
    .from("profils")
    .update(modification)
    .eq("id", id)
    .eq("statut", ancien)
    .select("id");

  if (error) {
    const message = traduire(error);
    if (message === MESSAGE_GENERIQUE) {
      console.error(`Erreur inattendue (${nomAction}) :`, error.code ?? "inconnue");
    }
    return { erreur: message };
  }
  if (!data || data.length === 0) return { erreur: MESSAGE_DEJA_TRAITE };

  revalidatePath("/admin/membres-statut");
  redirect(`/admin/membres-statut?resultat=${resultat}`);
}

export async function suspendreMembre(
  _etat: EtatStatut,
  formData: FormData,
): Promise<EtatStatut> {
  return changerStatut(
    formData,
    "valide",
    "suspendu",
    "suspendu",
    messagePourSuspension,
    "suspension",
  );
}

export async function reactiverMembre(
  _etat: EtatStatut,
  formData: FormData,
): Promise<EtatStatut> {
  return changerStatut(
    formData,
    "suspendu",
    "valide",
    "reactive",
    messagePourReactivation,
    "reactivation",
  );
}
