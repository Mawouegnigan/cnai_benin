import { PDFDocument, StandardFonts, degrees, rgb } from "pdf-lib";
import type { PDFFont } from "pdf-lib";
import qrcode from "qrcode-generator";
import { CACHET_SGN_PNG_BASE64, LOGO_CNAI_JPG_BASE64, SIGNATURE_SGN_PNG_BASE64 } from "./carte-assets";
import { ASSOCIATION, decouper, nettoyer } from "./quittance-pdf";

// Carte de membre : un badge recto seul, au format 54 x 84,5 mm (portrait),
// proportions de la carte CCB. Le PDF a exactement la taille du badge.
const MM = 72 / 25.4;
export const CARTE_LARGEUR = 54 * MM;
export const CARTE_HAUTEUR = 84.5 * MM;

// La photo doit arriver deja recadree a ce format (4/5) et en JPEG.
export const PHOTO_CARTE_PX = { largeur: 320, hauteur: 400 } as const;

// Couleurs du logo (vert et rouge mesures) ; le vert fonce, derive du vert
// du logo, sert aux petits textes pour qu'ils restent lisibles une fois plastifies.
const VERT = rgb(0.22, 0.63, 0.22);
const VERT_FONCE = rgb(0.1, 0.4, 0.15);
const VERT_PALE = rgb(0.93, 0.97, 0.93);
const ROUGE = rgb(0.97, 0.01, 0);
const BLANC = rgb(1, 1, 1);
const GRIS = rgb(0.45, 0.45, 0.45);

export type DonneesCarte = {
  nom: string;
  prenom: string;
  matricule: string;
  departement: string;
  dateDebut: string; // AAAA-MM-JJ, debut de l'adhesion en cours (date fixee du PDF)
  dateFin: string; // AAAA-MM-JJ, fin de l'adhesion en cours
  code: string; // code de verification de la carte (10 caracteres)
  urlVerification: string; // adresse complete imprimee dans le QR, terminee par /{code}
  photoJpeg: Uint8Array | null;
  modeSimulation: boolean;
};

const MOIS = [
  "janvier",
  "février",
  "mars",
  "avril",
  "mai",
  "juin",
  "juillet",
  "août",
  "septembre",
  "octobre",
  "novembre",
  "décembre",
];

// "2026-12-31" -> "31 décembre 2026". Lue a la main, sans Date ni fuseau : aucun
// decalage d'un jour possible. Renvoie null si le texte n'est pas une vraie date.
export function dateSansHeure(iso: string): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso);
  if (!m) return null;
  const annee = Number(m[1]);
  const mois = Number(m[2]);
  const jour = Number(m[3]);
  if (mois < 1 || mois > 12 || jour < 1) return null;
  const joursDuMois = new Date(Date.UTC(annee, mois, 0)).getUTCDate();
  if (jour > joursDuMois) return null;
  return `${jour === 1 ? "1er" : jour} ${MOIS[mois - 1]} ${annee}`;
}

// Abscisse qui centre un texte (deja nettoye) dans une zone de la largeur donnee.
export function centrerX(texte: string, police: PDFFont, taille: number, largeur: number): number {
  return (largeur - police.widthOfTextAtSize(texte, taille)) / 2;
}

// Plus grande taille (par pas de 0,25) qui tient dans la largeur, sans descendre
// sous tailleMin. Si meme tailleMin ne tient pas, tient vaut false.
export function tailleAjustee(
  texte: string,
  police: PDFFont,
  tailleMax: number,
  tailleMin: number,
  largeur: number,
): { taille: number; tient: boolean } {
  let taille = tailleMax;
  while (taille > tailleMin && police.widthOfTextAtSize(texte, taille) > largeur) {
    taille -= 0.25;
  }
  taille = Math.max(taille, tailleMin);
  return { taille, tient: police.widthOfTextAtSize(texte, taille) <= largeur };
}

function tronquer(texte: string, police: PDFFont, taille: number, largeur: number): string {
  if (police.widthOfTextAtSize(texte, taille) <= largeur) return texte;
  let court = texte;
  while (court.length > 1 && police.widthOfTextAtSize(`${court}...`, taille) > largeur) {
    court = court.slice(0, -1);
  }
  return `${court.trimEnd()}...`;
}

function octets(base64: string): Uint8Array {
  return Uint8Array.from(Buffer.from(base64, "base64"));
}

function estJpeg(o: Uint8Array): boolean {
  return o.length > 3 && o[0] === 0xff && o[1] === 0xd8 && o[2] === 0xff;
}

function verifier(d: DonneesCarte): { debut: Date } {
  if (!/^[A-HJ-NP-Z2-9]{10}$/.test(d.code)) throw new Error("Code de carte invalide.");
  if (!/^https?:\/\/[^\s/]+\/\S+$/.test(d.urlVerification) || !d.urlVerification.endsWith(`/${d.code}`)) {
    throw new Error("Adresse de verification invalide.");
  }
  if (!/^[A-Z0-9-]{3,30}$/.test(d.matricule)) throw new Error("Matricule invalide.");
  if (!d.nom.trim() || !d.prenom.trim()) throw new Error("Nom ou prenom vide.");
  if (!d.departement.trim()) throw new Error("Departement vide.");
  const debut = /^(\d{4})-(\d{2})-(\d{2})$/.exec(d.dateDebut);
  if (!debut || dateSansHeure(d.dateDebut) === null) throw new Error("Date de debut invalide.");
  if (dateSansHeure(d.dateFin) === null) throw new Error("Date de fin invalide.");
  if (d.photoJpeg && !estJpeg(d.photoJpeg)) throw new Error("La photo doit etre un JPEG.");
  return { debut: new Date(Date.UTC(Number(debut[1]), Number(debut[2]) - 1, Number(debut[3]))) };
}

export async function genererCartePdf(d: DonneesCarte): Promise<Uint8Array> {
  const { debut } = verifier(d);

  const pdf = await PDFDocument.create({ updateMetadata: false });
  const normal = await pdf.embedFont(StandardFonts.Helvetica);
  const gras = await pdf.embedFont(StandardFonts.HelveticaBold);
  const code = await pdf.embedFont(StandardFonts.CourierBold);
  const page = pdf.addPage([CARTE_LARGEUR, CARTE_HAUTEUR]);
  const L = CARTE_LARGEUR;
  const H = CARTE_HAUTEUR;
  // Les positions sont donnees depuis le haut de la carte (en points).
  const y = (haut: number) => H - haut;

  const centre = (texte: string, police: PDFFont, taille: number, x0: number, largeur: number, haut: number, couleur = VERT_FONCE) => {
    page.drawText(texte, { x: x0 + centrerX(texte, police, taille, largeur), y: y(haut), size: taille, font: police, color: couleur });
  };

  const ajuste = (texte: string, police: PDFFont, tailleMax: number, tailleMin: number, largeur: number) => {
    const propre = nettoyer(texte, police);
    const { taille, tient } = tailleAjustee(propre, police, tailleMax, tailleMin, largeur);
    return { texte: tient ? propre : tronquer(propre, police, taille, largeur), taille };
  };

  const rectArrondi = (x: number, haut: number, w: number, h: number, r: number, opts: { color?: ReturnType<typeof rgb>; borderColor?: ReturnType<typeof rgb>; borderWidth?: number }) => {
    const chemin = `M ${r} 0 H ${w - r} A ${r} ${r} 0 0 1 ${w} ${r} V ${h - r} A ${r} ${r} 0 0 1 ${w - r} ${h} H ${r} A ${r} ${r} 0 0 1 0 ${h - r} V ${r} A ${r} ${r} 0 0 1 ${r} 0 Z`;
    page.drawSvgPath(chemin, { x, y: y(haut), ...opts });
  };

  // Cadre fin de la carte.
  page.drawRectangle({ x: 1.5, y: 1.5, width: L - 3, height: H - 3, borderColor: VERT, borderWidth: 0.8 });

  // En-tete : logo a gauche, nom de l'association a droite, sur fond blanc.
  const logo = await pdf.embedJpg(octets(LOGO_CNAI_JPG_BASE64));
  page.drawImage(logo, { x: 7, y: y(6 + 44), width: 40, height: 44 });
  const nomAsso = nettoyer(ASSOCIATION.nom.toUpperCase(), gras);
  const lignesAsso = decouper(nomAsso, gras, 5.4, 94);
  const interligne = 6.8;
  let hautLigne = 28 - ((lignesAsso.length - 1) * interligne) / 2 + 1.9;
  for (const ligne of lignesAsso) {
    page.drawText(ligne, { x: 52, y: y(hautLigne), size: 5.4, font: gras, color: VERT_FONCE });
    hautLigne += interligne;
  }

  // Bandeau vert et filet rouge.
  page.drawRectangle({ x: 0, y: y(53 + 12), width: L, height: 12, color: VERT });
  centre("CARTE DE MEMBRE", gras, 7.6, 0, L, 61.4, BLANC);
  page.drawRectangle({ x: 0, y: y(65 + 1.8), width: L, height: 1.8, color: ROUGE });

  // Photo : cadre arrondi, image recadree 4/5 a l'interieur.
  const bord = 1.6;
  const photoL = 44;
  const photoH = 55;
  const cadreL = photoL + 2 * bord;
  const cadreH = photoH + 2 * bord;
  const cadreX = (L - cadreL) / 2;
  const cadreHaut = 71;
  if (d.photoJpeg) {
    const photo = await pdf.embedJpg(d.photoJpeg);
    page.drawImage(photo, { x: cadreX + bord, y: y(cadreHaut + bord + photoH), width: photoL, height: photoH });
    rectArrondi(cadreX, cadreHaut, cadreL, cadreH, 3, { borderColor: VERT, borderWidth: bord });
  } else {
    rectArrondi(cadreX, cadreHaut, cadreL, cadreH, 3, { color: VERT_PALE, borderColor: VERT, borderWidth: bord });
    centre("PHOTO", gras, 7, cadreX, cadreL, cadreHaut + cadreH / 2 + 2.5, GRIS);
  }

  // Identite.
  const nom = ajuste(d.nom.toUpperCase(), gras, 9.5, 6, 138);
  centre(nom.texte, gras, nom.taille, 0, L, 139.5, VERT_FONCE);
  const prenom = ajuste(d.prenom, normal, 8.2, 5.5, 138);
  centre(prenom.texte, normal, prenom.taille, 0, L, 148.5, rgb(0.1, 0.1, 0.1));

  // Matricule, en police a chasse fixe.
  const boiteL = 84;
  rectArrondi((L - boiteL) / 2, 153, boiteL, 13, 3, { color: VERT_PALE, borderColor: VERT, borderWidth: 0.9 });
  const matricule = ajuste(d.matricule, code, 9, 6, boiteL - 6);
  centre(matricule.texte, code, matricule.taille, 0, L, 162, VERT_FONCE);

  // Departement et validite.
  const dep = ajuste(`Département : ${d.departement}`, gras, 6.4, 4.5, 140);
  centre(dep.texte, gras, dep.taille, 0, L, 174.5, rgb(0.1, 0.1, 0.1));
  const fin = dateSansHeure(d.dateFin) as string;
  const valide = ajuste(`Valable jusqu’au ${fin}`, gras, 6.4, 4.5, 140);
  centre(valide.texte, gras, valide.taille, 0, L, 183, rgb(0.1, 0.1, 0.1));

  // QR de verification : modules dessines en vecteur, nets a toute taille.
  const qr = qrcode(0, "M");
  qr.addData(d.urlVerification);
  qr.make();
  const n = qr.getModuleCount();
  const calme = 2;
  const qrCote = 36;
  const qrX = 6;
  const qrHaut = 189;
  const tailleModule = qrCote / (n + 2 * calme);
  for (let r = 0; r < n; r++) {
    for (let c = 0; c < n; c++) {
      if (qr.isDark(r, c)) {
        page.drawRectangle({
          x: qrX + (c + calme) * tailleModule,
          y: y(qrHaut + (r + calme + 1) * tailleModule),
          width: tailleModule + 0.03,
          height: tailleModule + 0.03,
          color: rgb(0, 0, 0),
        });
      }
    }
  }
  const legendeQr = ajuste("Scanner pour vérifier", normal, 4.4, 3.6, qrCote + 4);
  centre(legendeQr.texte, normal, legendeQr.taille, qrX - 2, qrCote + 4, 228.6, GRIS);

  // Cachet et signature du Secretaire General National (la signature chevauche le cachet).
  const cachet = await pdf.embedPng(octets(CACHET_SGN_PNG_BASE64));
  page.drawImage(cachet, { x: 52, y: y(189 + 31.4), width: 34, height: 31.4 });
  const signature = await pdf.embedPng(octets(SIGNATURE_SGN_PNG_BASE64));
  page.drawImage(signature, { x: 78, y: y(197 + 18.3), width: 60, height: 18.3 });
  centre(nettoyer("Le Secrétaire Général National", gras), gras, 5, 48, 101, 226.5, VERT_FONCE);

  // Pied de page.
  page.drawRectangle({ x: 0, y: 0, width: L, height: H - 230.5, color: d.modeSimulation ? ROUGE : VERT });
  const pied = ajuste(d.modeSimulation ? "SIMULATION - SANS VALEUR" : `${ASSOCIATION.sigle}  -  ${ASSOCIATION.telephone}`, gras, 5.2, 4, 140);
  centre(pied.texte, gras, pied.taille, 0, L, 236, BLANC);

  // Filigrane de simulation, dessine en dernier avec une faible opacite.
  if (d.modeSimulation) {
    const texte = "SIMULATION";
    const taille = 24;
    const moitie = gras.widthOfTextAtSize(texte, taille) / 2;
    const decalage = moitie * Math.SQRT1_2;
    page.drawText(texte, {
      x: L / 2 - decalage,
      y: H / 2 - decalage,
      size: taille,
      font: gras,
      color: ROUGE,
      opacity: 0.14,
      rotate: degrees(45),
    });
  }

  pdf.setTitle(`Carte de membre ${d.matricule}`);
  pdf.setAuthor(ASSOCIATION.sigle);
  pdf.setCreator(ASSOCIATION.sigle);
  pdf.setProducer(ASSOCIATION.sigle);
  pdf.setCreationDate(debut);
  pdf.setModificationDate(debut);

  return await pdf.save();
}
