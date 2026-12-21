import type { PDFFont } from "pdf-lib";

// Carte de membre CNAI-Benin (badge 54 x 84,5 mm). Ce fichier ne lit jamais la base :
// il recoit des donnees deja pretes. Lot 2 : fonctions d'appui seulement.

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

// "2026-12-31" -> "31 décembre 2026". Le texte est lu a la main, jamais passe par Date :
// aucun decalage de fuseau n'est possible. Renvoie null si le format n'est pas AAAA-MM-JJ.
export function dateSansHeure(iso: string): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso);
  if (!m) return null;
  const mois = Number(m[2]);
  const jour = Number(m[3]);
  if (mois < 1 || mois > 12 || jour < 1 || jour > 31) return null;
  return `${jour}${jour === 1 ? "er" : ""} ${MOIS[mois - 1]} ${m[1]}`;
}

// Abscisse qui centre le texte dans une largeur donnee (largeur du badge ou d'un cadre).
export function centrerX(texte: string, police: PDFFont, taille: number, largeur: number): number {
  return (largeur - police.widthOfTextAtSize(texte, taille)) / 2;
}

// Plus grande taille (par pas de 0,25 pt) entre tailleMax et tailleMin qui tient dans la
// largeur. Si meme tailleMin ne tient pas, tient vaut false : l'appelant decide quoi faire.
export function tailleAjustee(
  texte: string,
  police: PDFFont,
  tailleMax: number,
  tailleMin: number,
  largeur: number,
): { taille: number; tient: boolean } {
  for (let t = tailleMax; t >= tailleMin; t -= 0.25) {
    if (police.widthOfTextAtSize(texte, t) <= largeur) return { taille: t, tient: true };
  }
  return { taille: tailleMin, tient: false };
}
