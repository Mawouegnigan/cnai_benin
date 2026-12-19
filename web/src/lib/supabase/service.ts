import "server-only";
import { createClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/types";
import { creerClientServeur } from "@/lib/supabase/serveur";
import { genererQuittancePdf } from "@/lib/quittance-pdf";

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

export class ErreurQuittanceService extends Error {
  readonly code: string;

  constructor(message: string, code: string) {
    super(message);
    this.name = "ErreurQuittanceService";
    this.code = code;
  }
}

// Le client n'est jamais exporte : ce module est le seul endroit ou la cle
// de service est utilisee, et il ne donne acces qu'aux fonctions de paiement
// et de quittance exportees ci-dessous.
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

const DUREE_LIEN_SECONDES = 60;
const MOTIF_UUID = /^[0-9a-fA-F-]{36}$/;
const MOTIF_NUMERO = /^[A-Za-z0-9-]+$/;

// Renvoie un lien de telechargement signe (60 s) vers le PDF d'une quittance.
// La lecture se fait avec la session du membre : la RLS decide qui voit quoi.
// Le PDF est genere a la premiere consultation, depose dans le bucket prive
// "quittances" sous {profil_id}/{numero}.pdf, puis pdf_path est pose une fois.
// Chaque etape se rejoue sans dommage si une precedente a echoue.
export async function obtenirLienQuittance(
  quittanceId: string,
): Promise<string> {
  if (typeof quittanceId !== "string" || !MOTIF_UUID.test(quittanceId)) {
    throw new ErreurQuittanceService(
      "Identifiant de quittance invalide.",
      "identifiant",
    );
  }

  const membre = await creerClientServeur();
  const { data: q, error: erreurLecture } = await membre
    .from("quittances")
    .select(
      "id, numero, code_verification, type, montant_fcfa, beneficiaire_nom, emise_le, mode_simulation, pdf_path, paiements(profil_id)",
    )
    .eq("id", quittanceId)
    .maybeSingle();

  if (erreurLecture) {
    throw new ErreurQuittanceService(
      "Lecture de la quittance refusee par la base.",
      "lecture",
    );
  }
  if (!q) {
    throw new ErreurQuittanceService("Quittance introuvable.", "introuvable");
  }

  const profilId = q.paiements?.profil_id ?? null;
  if (!profilId) {
    throw new ErreurQuittanceService(
      "Quittance sans compte membre : non prise en charge pour l'instant.",
      "sans_membre",
    );
  }
  if (!MOTIF_UUID.test(profilId) || !MOTIF_NUMERO.test(q.numero)) {
    throw new ErreurQuittanceService(
      "Chemin de quittance invalide.",
      "chemin",
    );
  }

  const chemin = `${profilId}/${q.numero}.pdf`;
  const service = creerClientService();

  if (q.pdf_path !== null && q.pdf_path !== chemin) {
    throw new ErreurQuittanceService(
      "Chemin de quittance inattendu.",
      "chemin",
    );
  }

  if (q.pdf_path === null) {
    let octets: Uint8Array;
    try {
      octets = await genererQuittancePdf({
        numero: q.numero,
        codeVerification: q.code_verification,
        type: q.type,
        montantFcfa: q.montant_fcfa,
        beneficiaireNom: q.beneficiaire_nom,
        emiseLe: q.emise_le,
        modeSimulation: q.mode_simulation,
      });
    } catch {
      throw new ErreurQuittanceService(
        "Generation du PDF de quittance impossible.",
        "pdf",
      );
    }

    const { error: erreurDepot } = await service.storage
      .from("quittances")
      .upload(chemin, octets, {
        contentType: "application/pdf",
        upsert: false,
      });
    // Course : une autre requete a depose le fichier entre-temps, on le garde.
    if (erreurDepot && !/already exists|duplicate/i.test(erreurDepot.message)) {
      throw new ErreurQuittanceService(
        "Depot du PDF de quittance refuse par le stockage.",
        "stockage",
      );
    }

    // pdf_path ne se pose qu'une fois : le filtre evite une erreur si une
    // autre requete l'a deja pose.
    const { error: erreurChemin } = await service
      .from("quittances")
      .update({ pdf_path: chemin })
      .eq("id", q.id)
      .is("pdf_path", null);
    if (erreurChemin) {
      throw new ErreurQuittanceService(
        "Enregistrement du chemin du PDF refuse par la base.",
        "enregistrement",
      );
    }
  }

  const { data: lien, error: erreurLien } = await service.storage
    .from("quittances")
    .createSignedUrl(chemin, DUREE_LIEN_SECONDES, {
      download: `${q.numero}.pdf`,
    });
  if (erreurLien || !lien?.signedUrl) {
    throw new ErreurQuittanceService(
      "Creation du lien de telechargement impossible.",
      "lien",
    );
  }

  return lien.signedUrl;
}