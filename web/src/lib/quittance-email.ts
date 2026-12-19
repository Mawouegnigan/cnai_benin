import "server-only";
import { ASSOCIATION, libelleType } from "@/lib/quittance-pdf";

// Envoi de l'e-mail de quittance avec le PDF en piece jointe (API Brevo).
// Ce module ne touche pas a la base : la reservation et le suivi des envois
// se font dans lib/supabase/service.ts.

const URL_BREVO = "https://api.brevo.com/v3/smtp/email";
const DELAI_MS = 15000;

export class ErreurEmailQuittance extends Error {
  readonly statut: number | null;

  constructor(message: string, statut: number | null = null) {
    super(message);
    this.name = "ErreurEmailQuittance";
    this.statut = statut;
  }
}

export type DonneesEmailQuittance = {
  destinataireEmail: string;
  destinataireNom: string;
  numero: string;
  type: string;
  montantFcfa: number;
  emiseLe: string;
  modeSimulation: boolean;
  pdf: Uint8Array;
};

function echapperHtml(texte: string): string {
  return texte
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function formaterMontant(montant: number): string {
  return new Intl.NumberFormat("fr-FR")
    .format(montant)
    .replace(/[\u202f\u00a0]/g, " ");
}

function formaterDate(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return date.toLocaleDateString("fr-FR", {
    timeZone: "Africa/Porto-Novo",
    day: "numeric",
    month: "long",
    year: "numeric",
  });
}

function lireConfiguration() {
  const cle = process.env.BREVO_API_KEY;
  const expediteur = process.env.BREVO_SENDER_EMAIL;
  const nomExpediteur = process.env.BREVO_SENDER_NAME;
  const repondreA = process.env.BREVO_REPLY_TO;

  if (!cle || !expediteur) {
    throw new ErreurEmailQuittance(
      "Variables manquantes : BREVO_API_KEY et BREVO_SENDER_EMAIL doivent etre definies.",
    );
  }

  return {
    cle,
    expediteur,
    nomExpediteur: nomExpediteur || "CNAI-Bénin",
    repondreA: repondreA || null,
  };
}

export async function envoyerEmailQuittance(
  d: DonneesEmailQuittance,
): Promise<void> {
  const config = lireConfiguration();

  const montant = formaterMontant(d.montantFcfa);
  const date = formaterDate(d.emiseLe);
  const libelle = libelleType(d.type);
  const mentionSimulation = d.modeSimulation
    ? "Cette quittance a été émise en mode simulation (essai) et n'a aucune valeur comptable."
    : null;

  const lignes = [
    `Bonjour ${d.destinataireNom},`,
    `Nous confirmons la bonne réception de votre paiement de ${montant} FCFA (${libelle}) du ${date}.`,
    `Votre quittance n° ${d.numero} est jointe à ce message au format PDF. Conservez-la : elle sert de preuve de paiement.`,
    ...(mentionSimulation ? [mentionSimulation] : []),
    `Pour toute question, répondez à ce message ou écrivez à ${ASSOCIATION.email}.`,
    ASSOCIATION.nom,
  ];

  const texte = lignes.join("\n\n");
  const html = lignes
    .map((ligne) => `<p>${echapperHtml(ligne)}</p>`)
    .join("\n");

  const corps = {
    sender: { name: config.nomExpediteur, email: config.expediteur },
    to: [{ email: d.destinataireEmail, name: d.destinataireNom }],
    ...(config.repondreA ? { replyTo: { email: config.repondreA } } : {}),
    subject: `Votre quittance ${d.numero} - CNAI-Bénin`,
    htmlContent: html,
    textContent: texte,
    attachment: [
      {
        name: `${d.numero}.pdf`,
        content: Buffer.from(d.pdf).toString("base64"),
      },
    ],
  };

  let reponse: Response;
  try {
    reponse = await fetch(URL_BREVO, {
      method: "POST",
      headers: {
        accept: "application/json",
        "content-type": "application/json",
        "api-key": config.cle,
      },
      body: JSON.stringify(corps),
      signal: AbortSignal.timeout(DELAI_MS),
    });
  } catch {
    throw new ErreurEmailQuittance("Brevo injoignable ou delai depasse.");
  }

  if (!reponse.ok) {
    let detail = "";
    try {
      detail = (await reponse.text()).slice(0, 200);
    } catch {
      detail = "";
    }
    throw new ErreurEmailQuittance(
      `Brevo a refuse l'envoi (HTTP ${reponse.status}) ${detail}`.trim(),
      reponse.status,
    );
  }
}
