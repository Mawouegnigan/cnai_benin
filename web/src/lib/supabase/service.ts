import "server-only";
import { createClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/types";

export type ResultatConfirmation =
  | "confirme"
  | "deja_confirme"
  | "confirmation_tardive";

const RESULTATS_CONFIRMATION: readonly string[] = [
  "confirme",
  "deja_confirme",
  "confirmation_tardive",
];

export class ErreurPaiementService extends Error {
  readonly code: string | null;

  constructor(message: string, code: string | null = null) {
    super(message);
    this.name = "ErreurPaiementService";
    this.code = code;
  }
}

// Le client n'est jamais exporte : ce module est le seul endroit ou la cle
// de service est utilisee, et il ne donne acces qu'aux trois fonctions de paiement.
function creerClientService() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const cle = process.env.SUPABASE_SERVICE_ROLE_KEY;

  if (!url || !cle) {
    throw new Error(
      "Variables manquantes : NEXT_PUBLIC_SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY doivent etre definies dans web/.env.local",
    );
  }

  return createClient<Database>(url, cle, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export async function creerPaiementInscription(
  profilId: string,
): Promise<string> {
  if (typeof profilId !== "string" || profilId.length === 0) {
    throw new ErreurPaiementService("Identifiant de membre invalide.");
  }

  const client = creerClientService();
  const { data, error } = await client.rpc("creer_paiement_inscription", {
    p_profil: profilId,
  });

  if (error) {
    throw new ErreurPaiementService(
      "Creation du paiement refusee par la base.",
      error.code,
    );
  }
  if (typeof data !== "string" || data.length === 0) {
    throw new ErreurPaiementService("Reponse inattendue de la base.");
  }

  return data;
}

export async function confirmerPaiement(
  reference: string,
  montant: number,
  devise: string,
): Promise<ResultatConfirmation> {
  if (typeof reference !== "string" || reference.length === 0) {
    throw new ErreurPaiementService("Reference de paiement invalide.");
  }
  if (!Number.isInteger(montant) || montant <= 0) {
    throw new ErreurPaiementService("Montant invalide.");
  }
  if (typeof devise !== "string" || devise.length === 0) {
    throw new ErreurPaiementService("Devise invalide.");
  }

  const client = creerClientService();
  const { data, error } = await client.rpc("confirmer_paiement", {
    p_reference: reference,
    p_montant: montant,
    p_devise: devise,
  });

  if (error) {
    throw new ErreurPaiementService(
      "Confirmation du paiement refusee par la base.",
      error.code,
    );
  }
  if (typeof data !== "string" || !RESULTATS_CONFIRMATION.includes(data)) {
    throw new ErreurPaiementService("Reponse inattendue de la base.");
  }

  return data as ResultatConfirmation;
}

export async function creerPaiementCotisation(
  profilId: string,
  nbMois: number,
): Promise<string> {
  if (typeof profilId !== "string" || profilId.length === 0) {
    throw new ErreurPaiementService("Identifiant de membre invalide.");
  }
  if (!Number.isInteger(nbMois) || nbMois < 1 || nbMois > 12) {
    throw new ErreurPaiementService("Nombre de mois invalide.", "22023");
  }

  const client = creerClientService();
  const { data, error } = await client.rpc("creer_paiement_cotisation", {
    p_profil: profilId,
    p_nb_mois: nbMois,
  });

  if (error) {
    throw new ErreurPaiementService(
      "Creation du paiement refusee par la base.",
      error.code,
    );
  }
  if (typeof data !== "string" || data.length === 0) {
    throw new ErreurPaiementService("Reponse inattendue de la base.");
  }

  return data;
}