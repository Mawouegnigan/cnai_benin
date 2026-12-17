"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import {
  confirmerPaiement,
  creerPaiementCotisation,
  ErreurPaiementService,
} from "@/lib/supabase/service";

export type EtatCotisation = { erreur: string | null };

const PAGE = "/espace/cotisation";
const MESSAGE_GENERIQUE =
  "Le paiement n'a pas pu aboutir. Veuillez réessayer dans un instant.";
const MESSAGE_REEL =
  "Ce paiement n'est pas un paiement de test : il ne peut pas être simulé.";

type Client = Awaited<ReturnType<typeof creerClientServeur>>;

// Le code SQLSTATE vient de la base ; le message brut n'est jamais montre.
function messagePourCode(code: string | null): string {
  switch (code) {
    case "22023":
      return "Le nombre de mois est invalide.";
    case "23514":
      return "Ce paiement n'est pas possible : nombre de mois au-delà du maximum payable d'avance, autre paiement en cours ou profil non autorisé.";
    case "P0002":
      return "Profil ou paiement introuvable. Actualisez la page.";
    default:
      return MESSAGE_GENERIQUE;
  }
}

function traiterErreur(e: unknown): EtatCotisation {
  if (e instanceof ErreurPaiementService) {
    return { erreur: messagePourCode(e.code) };
  }
  console.error("Cotisation : erreur inattendue");
  return { erreur: MESSAGE_GENERIQUE };
}

async function ouvrirSession() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");
  return { supabase, profilId: user.id };
}

function lireCotisationEnAttente(supabase: Client, profilId: string) {
  return supabase
    .from("paiements")
    .select("montant_fcfa, nb_mois, mode_simulation")
    .eq("profil_id", profilId)
    .eq("type", "cotisation")
    .eq("statut", "en_attente")
    .maybeSingle();
}

// Seul le nombre de mois vient du navigateur : identite = session serveur,
// montant et droit de payer = fonction SQL.
export async function payerCotisation(
  _etat: EtatCotisation,
  donnees: FormData,
): Promise<EtatCotisation> {
  const { profilId } = await ouvrirSession();

  const nbMois = Number(donnees.get("nbMois"));
  if (!Number.isInteger(nbMois) || nbMois < 1 || nbMois > 12) {
    return { erreur: "Choisissez un nombre de mois entre 1 et 12." };
  }

  try {
    await creerPaiementCotisation(profilId, nbMois);
  } catch (e) {
    return traiterErreur(e);
  }

  revalidatePath(PAGE);
  return { erreur: null };
}

// Aucune valeur ne vient du navigateur.
export async function simulerCotisation(): Promise<EtatCotisation> {
  const { supabase, profilId } = await ouvrirSession();

  const avant = await lireCotisationEnAttente(supabase, profilId);
  if (avant.error) return { erreur: MESSAGE_GENERIQUE };
  if (!avant.data) return { erreur: "Aucun paiement en cours à confirmer." };
  if (!avant.data.mode_simulation) return { erreur: MESSAGE_REEL };
  if (avant.data.nb_mois === null) return { erreur: MESSAGE_GENERIQUE };

  try {
    // Renvoie la reference du paiement recent, ou en recree un s'il a expire.
    const reference = await creerPaiementCotisation(profilId, avant.data.nb_mois);
    const apres = await lireCotisationEnAttente(supabase, profilId);
    if (apres.error || !apres.data) return { erreur: MESSAGE_GENERIQUE };
    if (!apres.data.mode_simulation) return { erreur: MESSAGE_REEL };
    await confirmerPaiement(reference, apres.data.montant_fcfa, "XOF");
  } catch (e) {
    return traiterErreur(e);
  }

  revalidatePath(PAGE);
  return { erreur: null };
}
