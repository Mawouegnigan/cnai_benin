import { PDFDocument, StandardFonts, degrees, rgb } from "pdf-lib";
import type { PDFFont } from "pdf-lib";

// Identite de l'association imprimee sur chaque quittance.
export const ASSOCIATION = {
  nom: "Creuset National des Aspirants et Instituteurs du Bénin",
  sigle: "CNAI-BENIN",
  telephone: "+229 01 67 31 50 25",
  email: "cnaibenin514@gmail.com",
} as const;

// Copie figee de la quittance telle que la base l'a emise (table quittances).
export type DonneesQuittance = {
  numero: string;
  codeVerification: string;
  type: string;
  montantFcfa: number;
  beneficiaireNom: string;
  emiseLe: string;
  modeSimulation: boolean;
};

const LARGEUR = 595.28;
const HAUTEUR = 841.89;
const CADRE = 30;
const MARGE = 60;

const BLEU = rgb(0.08, 0.22, 0.4);
const BLANC = rgb(1, 1, 1);
const NOIR = rgb(0.1, 0.1, 0.1);
const GRIS = rgb(0.38, 0.38, 0.38);
const GRIS_LIGNE = rgb(0.8, 0.8, 0.8);
const FOND_MONTANT = rgb(0.94, 0.96, 0.99);
const ROUGE = rgb(0.75, 0.1, 0.1);

// Meme regle que la base : tout ce qui n'est pas une inscription, un
// renouvellement ou une cotisation est un don.
export function libelleType(type: string): string {
  switch (type) {
    case "inscription":
      return "Frais d’inscription";
    case "renouvellement":
      return "Renouvellement de la carte d’adhérent";
    case "cotisation":
      return "Cotisation mensuelle";
    default:
      return "Don";
  }
}

// Les polices standard du PDF ne dessinent que le jeu WinAnsi : un caractere
// hors de ce jeu ferait echouer toute la generation. On garde ce qui est connu,
// on retire l'accent sinon, et on remplace le reste par un point d'interrogation.
export function nettoyer(texte: string, police: PDFFont): string {
  const connus = new Set(police.getCharacterSet());
  let sortie = "";
  for (const c of texte.normalize("NFC")) {
    const code = c.codePointAt(0) ?? 0;
    if (code < 32 || code === 127 || /\s/u.test(c)) {
      sortie += " ";
    } else if (connus.has(code)) {
      sortie += c;
    } else {
      const base = c.normalize("NFD").charAt(0);
      sortie += connus.has(base.codePointAt(0) ?? 0) ? base : "?";
    }
  }
  return sortie.replace(/ {2,}/g, " ").trim();
}

export function decouper(texte: string, police: PDFFont, taille: number, largeur: number): string[] {
  const lignes: string[] = [];
  let courante = "";
  for (const mot of texte.split(" ")) {
    const essai = courante ? `${courante} ${mot}` : mot;
    if (!courante || police.widthOfTextAtSize(essai, taille) <= largeur) {
      courante = essai;
    } else {
      lignes.push(courante);
      courante = mot;
    }
  }
  if (courante) lignes.push(courante);
  return lignes;
}

function formaterMontant(montant: number): string {
  return String(montant).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
}

function formaterDate(date: Date): string {
  const zone = "Africa/Porto-Novo";
  const jour = new Intl.DateTimeFormat("fr-FR", {
    timeZone: zone,
    day: "numeric",
    month: "long",
    year: "numeric",
  }).format(date);
  const heure = new Intl.DateTimeFormat("fr-FR", {
    timeZone: zone,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).format(date);
  return `${jour} à ${heure}`;
}

export async function genererQuittancePdf(d: DonneesQuittance): Promise<Uint8Array> {
  if (!Number.isInteger(d.montantFcfa) || d.montantFcfa <= 0) {
    throw new Error("Montant de quittance invalide.");
  }
  const date = new Date(d.emiseLe);
  if (Number.isNaN(date.getTime())) {
    throw new Error("Date de quittance invalide.");
  }

  const pdf = await PDFDocument.create({ updateMetadata: false });
  const normal = await pdf.embedFont(StandardFonts.Helvetica);
  const gras = await pdf.embedFont(StandardFonts.HelveticaBold);
  const code = await pdf.embedFont(StandardFonts.CourierBold);
  const page = pdf.addPage([LARGEUR, HAUTEUR]);

  const centrer = (texte: string, y: number, taille: number, police: PDFFont, couleur = NOIR) => {
    const propre = nettoyer(texte, police);
    const largeur = police.widthOfTextAtSize(propre, taille);
    page.drawText(propre, { x: (LARGEUR - largeur) / 2, y, size: taille, font: police, color: couleur });
  };

  // Cadre et bandeau d'en-tete.
  page.drawRectangle({
    x: CADRE,
    y: CADRE,
    width: LARGEUR - 2 * CADRE,
    height: HAUTEUR - 2 * CADRE,
    borderColor: BLEU,
    borderWidth: 1.5,
  });
  const hauteurBandeau = 90;
  page.drawRectangle({
    x: CADRE,
    y: HAUTEUR - CADRE - hauteurBandeau,
    width: LARGEUR - 2 * CADRE,
    height: hauteurBandeau,
    color: BLEU,
  });
  const lignesNom = decouper(nettoyer(ASSOCIATION.nom, gras), gras, 14, LARGEUR - 2 * MARGE);
  let yNom = HAUTEUR - CADRE - 36 + (lignesNom.length - 1) * 9;
  for (const ligne of lignesNom) {
    centrer(ligne, yNom, 14, gras, BLANC);
    yNom -= 18;
  }
  centrer(ASSOCIATION.sigle, HAUTEUR - CADRE - hauteurBandeau + 16, 11, normal, BLANC);

  // Titre et numero.
  let y = HAUTEUR - CADRE - hauteurBandeau - 55;
  centrer("QUITTANCE", y, 28, gras, BLEU);
  y -= 24;
  centrer(`N° ${d.numero}`, y, 12, normal, GRIS);
  y -= 22;
  if (d.modeSimulation) {
    centrer("SIMULATION : document sans valeur, aucun paiement réel n’a été effectué.", y, 10, gras, ROUGE);
    y -= 18;
  }
  y -= 4;
  page.drawLine({
    start: { x: MARGE, y },
    end: { x: LARGEUR - MARGE, y },
    thickness: 0.8,
    color: GRIS_LIGNE,
  });
  y -= 34;

  // Lignes d'information : libelle a gauche, valeur a droite (sur plusieurs lignes si besoin).
  const xValeur = MARGE + 140;
  const largeurValeur = LARGEUR - MARGE - xValeur;
  const ligneInfo = (libelle: string, valeur: string, police: PDFFont, taille: number) => {
    page.drawText(nettoyer(libelle, normal), { x: MARGE, y, size: 10, font: normal, color: GRIS });
    const lignes = decouper(nettoyer(valeur, police), police, taille, largeurValeur);
    lignes.forEach((ligne, i) => {
      page.drawText(ligne, { x: xValeur, y: y - i * 15, size: taille, font: police, color: NOIR });
    });
    y -= Math.max(30, lignes.length * 15 + 14);
  };
  ligneInfo("Reçu de", d.beneficiaireNom, gras, 12);
  ligneInfo("Objet du paiement", libelleType(d.type), normal, 12);
  ligneInfo("Date d’émission", formaterDate(date), normal, 12);
  ligneInfo("Code de vérification", d.codeVerification, code, 13);

  // Encadre du montant.
  y -= 6;
  const hauteurMontant = 74;
  page.drawRectangle({
    x: MARGE,
    y: y - hauteurMontant,
    width: LARGEUR - 2 * MARGE,
    height: hauteurMontant,
    color: FOND_MONTANT,
    borderColor: BLEU,
    borderWidth: 1,
  });
  centrer("Montant reçu", y - 22, 10, normal, GRIS);
  centrer(`${formaterMontant(d.montantFcfa)} FCFA`, y - 54, 26, gras, BLEU);
  y -= hauteurMontant + 30;

  // Attestation.
  const attestation = nettoyer(
    `Le ${ASSOCIATION.sigle} atteste avoir reçu la somme indiquée ci-dessus, au titre de l’objet mentionné.`,
    normal,
  );
  decouper(attestation, normal, 10.5, LARGEUR - 2 * MARGE).forEach((ligne, i) => {
    page.drawText(ligne, { x: MARGE, y: y - i * 15, size: 10.5, font: normal, color: NOIR });
  });

  // Pied de page.
  const yPied = CADRE + 50;
  page.drawLine({
    start: { x: MARGE, y: yPied + 22 },
    end: { x: LARGEUR - MARGE, y: yPied + 22 },
    thickness: 0.8,
    color: GRIS_LIGNE,
  });
  centrer("Document émis électroniquement. Conservez-le comme preuve de paiement.", yPied, 9, normal, GRIS);
  centrer(`Téléphone : ${ASSOCIATION.telephone}  -  E-mail : ${ASSOCIATION.email}`, yPied - 14, 9, normal, GRIS);

  // Filigrane de simulation, dessine en dernier avec une faible opacite : il reste
  // visible meme au-dessus de l'encadre du montant, et le texte reste lisible.
  if (d.modeSimulation) {
    const texte = "SIMULATION";
    const taille = 80;
    const moitie = gras.widthOfTextAtSize(texte, taille) / 2;
    const decalage = moitie * Math.SQRT1_2;
    page.drawText(texte, {
      x: LARGEUR / 2 - decalage,
      y: HAUTEUR / 2 - decalage,
      size: taille,
      font: gras,
      color: ROUGE,
      opacity: 0.12,
      rotate: degrees(45),
    });
  }

  pdf.setTitle(`Quittance ${d.numero}`);
  pdf.setAuthor(ASSOCIATION.sigle);
  pdf.setCreator(ASSOCIATION.sigle);
  pdf.setProducer(ASSOCIATION.sigle);
  pdf.setCreationDate(date);
  pdf.setModificationDate(date);

  return await pdf.save();
}
