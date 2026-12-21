import sharp from "sharp";
import { PHOTO_CARTE_PX } from "./carte-pdf";

// Prepare la photo d'un membre pour sa carte : JPEG de 320 x 400 px (format 4/5),
// quelle que soit l'image d'origine (JPEG, PNG ou WebP, de taille quelconque).
// Renvoie null si l'image est absente, illisible ou demesuree : la carte affiche
// alors le cadre « PHOTO » au lieu de bloquer le membre. L'appelant journalise.
const TAILLE_MAX_ENTREE = 5 * 1024 * 1024; // le bucket impose deja 2 Mo
const PIXELS_MAX = 40_000_000; // protege la memoire du serveur (images piegees)

export async function preparerPhotoCarte(entree: Uint8Array): Promise<Uint8Array | null> {
  if (entree.length === 0 || entree.length > TAILLE_MAX_ENTREE) return null;
  try {
    const sortie = await sharp(entree, { limitInputPixels: PIXELS_MAX, failOn: "error" })
      .rotate() // applique l'orientation EXIF des photos de telephone
      .flatten({ background: "#ffffff" }) // fond blanc sous une image transparente
      .resize(PHOTO_CARTE_PX.largeur, PHOTO_CARTE_PX.hauteur, {
        fit: "cover",
        position: sharp.strategy.attention, // garde la zone la plus marquee (le visage)
      })
      .toColourspace("srgb")
      .jpeg({ quality: 85, progressive: false })
      .toBuffer();
    return new Uint8Array(sortie);
  } catch {
    return null;
  }
}
