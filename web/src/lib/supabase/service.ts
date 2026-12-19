import "server-only";
import { after } from "next/server";
import { createClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/types";
import { creerClientServeur } from "@/lib/supabase/serveur";
import { genererQuittancePdf } from "@/lib/quittance-pdf";
import { envoyerEmailQuittance } from "@/lib/quittance-email";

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

  const resultat = data as ResultatConfirmation;
  // Seul "confirme" a emis une quittance dans cet appel : on tente l'envoi
  // de l'e-mail apres la reponse. Les deux autres valeurs ne declenchent rien.
  if (resultat === "confirme") {
    declencherEnvoiQuittance(reference);
  }

  return resultat;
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

// ---------------------------------------------------------------
// Envoi de l'e-mail de quittance (migrations 34 et 35)
// ---------------------------------------------------------------

// Les fonctions SQL d'envoi ne sont pas dans types.ts (non regenere) : les deux
// appels sont types ici, localement. A supprimer apres regeneration de types.ts.
type ReponseRpc = {
  data: unknown;
  error: { code?: string; message: string } | null;
};
type ClientRpcLibre = {
  rpc: (
    fonction: string,
    args: Record<string, unknown>,
  ) => PromiseLike<ReponseRpc>;
};

type LigneEnvoiQuittance = {
  quittance_id: string;
  numero: string;
  code_verification: string;
  type: string;
  montant_fcfa: number;
  beneficiaire_nom: string;
  beneficiaire_email: string | null;
  mode_simulation: boolean;
  emise_le: string;
};

export type BilanRattrapage = {
  reservees: number;
  envoyees: number;
  echouees: number;
};

// Interrupteur : sans cette variable, les quittances de paiements simules
// restent en_attente (aucun e-mail), et partiront au rattrapage une fois activee.
function envoiSimulationActif(): boolean {
  return process.env.QUITTANCE_EMAIL_SIMULATION === "oui";
}

function estLigneEnvoi(v: unknown): v is LigneEnvoiQuittance {
  if (typeof v !== "object" || v === null) return false;
  const l = v as Record<string, unknown>;
  return (
    typeof l.quittance_id === "string" &&
    typeof l.numero === "string" &&
    typeof l.code_verification === "string" &&
    typeof l.type === "string" &&
    typeof l.montant_fcfa === "number" &&
    typeof l.beneficiaire_nom === "string" &&
    (l.beneficiaire_email === null || typeof l.beneficiaire_email === "string") &&
    typeof l.mode_simulation === "boolean" &&
    typeof l.emise_le === "string"
  );
}

async function reserverEnvoisQuittance(
  reference: string | null,
  limite: number,
): Promise<LigneEnvoiQuittance[]> {
  const client = creerClientService() as unknown as ClientRpcLibre;
  const { data, error } = await client.rpc("reserver_envois_quittance", {
    p_reference: reference,
    p_limite: limite,
    p_avec_simulation: envoiSimulationActif(),
  });

  if (error) {
    throw new ErreurQuittanceService(
      "Reservation de l'envoi refusee par la base.",
      "reservation",
    );
  }
  if (!Array.isArray(data) || !data.every(estLigneEnvoi)) {
    throw new ErreurQuittanceService(
      "Reponse inattendue de la base.",
      "reservation",
    );
  }

  return data;
}

async function terminerEnvoiQuittance(
  quittanceId: string,
  succes: boolean,
  erreur: string | null,
): Promise<void> {
  const client = creerClientService() as unknown as ClientRpcLibre;
  const { error } = await client.rpc("terminer_envoi_quittance", {
    p_quittance_id: quittanceId,
    p_succes: succes,
    p_erreur: erreur,
  });

  if (error) {
    throw new ErreurQuittanceService(
      "Cloture de l'envoi refusee par la base.",
      "cloture",
    );
  }
}

// Traite une ligne deja reservee. Ne leve jamais : renvoie true si l'e-mail est parti.
async function traiterEnvoiQuittance(
  l: LigneEnvoiQuittance,
): Promise<boolean> {
  if (!l.beneficiaire_email) {
    try {
      await terminerEnvoiQuittance(l.quittance_id, false, "adresse e-mail absente");
    } catch (e) {
      console.error("Quittance : cloture impossible", e);
    }
    return false;
  }

  try {
    const pdf = await genererQuittancePdf({
      numero: l.numero,
      codeVerification: l.code_verification,
      type: l.type,
      montantFcfa: l.montant_fcfa,
      beneficiaireNom: l.beneficiaire_nom,
      emiseLe: l.emise_le,
      modeSimulation: l.mode_simulation,
    });
    await envoyerEmailQuittance({
      destinataireEmail: l.beneficiaire_email,
      destinataireNom: l.beneficiaire_nom,
      numero: l.numero,
      type: l.type,
      montantFcfa: l.montant_fcfa,
      emiseLe: l.emise_le,
      modeSimulation: l.mode_simulation,
      pdf,
    });
  } catch (e) {
    const message = e instanceof Error ? e.message : "erreur inconnue";
    console.error("Quittance : envoi echoue", l.numero, message);
    try {
      await terminerEnvoiQuittance(l.quittance_id, false, message);
    } catch (e2) {
      console.error("Quittance : cloture impossible", e2);
    }
    return false;
  }

  try {
    await terminerEnvoiQuittance(l.quittance_id, true, null);
  } catch (e) {
    // L'e-mail est parti : la ligne restera en_cours puis sera reprise
    // apres 15 minutes (risque de doublon accepte, jamais de perte).
    console.error("Quittance : cloture impossible apres envoi", e);
  }
  return true;
}

// Envoi immediat apres une confirmation. Ne leve jamais.
async function envoyerQuittancePourReference(reference: string): Promise<void> {
  try {
    const lignes = await reserverEnvoisQuittance(reference, 1);
    for (const l of lignes) {
      await traiterEnvoiQuittance(l);
    }
  } catch (e) {
    console.error("Quittance : envoi immediat impossible", e);
  }
}

// Lance l'envoi apres l'envoi de la reponse a l'utilisateur. Hors requete,
// after() leve : on laisse alors le rattrapage quotidien s'en charger.
function declencherEnvoiQuittance(reference: string): void {
  try {
    after(() => envoyerQuittancePourReference(reference));
  } catch (e) {
    console.error("Quittance : envoi differe au rattrapage", e);
  }
}

// Rattrapage planifie : reprend les lignes en_attente, echouees (moins de
// 5 tentatives) ou restees en_cours trop longtemps.
export async function rattraperEnvoisQuittance(
  limite: number = 25,
): Promise<BilanRattrapage> {
  if (!Number.isInteger(limite) || limite < 1 || limite > 100) {
    throw new ErreurQuittanceService("Limite invalide.", "limite");
  }

  const lignes = await reserverEnvoisQuittance(null, limite);
  let envoyees = 0;
  for (const l of lignes) {
    if (await traiterEnvoiQuittance(l)) envoyees += 1;
  }
  return {
    reservees: lignes.length,
    envoyees,
    echouees: lignes.length - envoyees,
  };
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