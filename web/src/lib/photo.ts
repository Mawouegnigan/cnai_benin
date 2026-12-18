import type { creerClientServeur } from "@/lib/supabase/serveur";

// Regles communes (navigateur et serveur) pour la photo de profil.
// Le bucket "photos" impose aussi 2 Mo et JPEG/PNG/WebP : ce sont les memes limites.
export const PHOTO_TAILLE_MAX = 2 * 1024 * 1024;
export const PHOTO_TYPES_ACCEPTES = "image/jpeg,image/png,image/webp";
export const PHOTO_MESSAGE_FORMAT = "La photo doit être au format JPEG, PNG ou WebP.";
export const PHOTO_MESSAGE_TAILLE = "La photo est trop lourde (2 Mo maximum).";

export type PhotoVerifiee = { octets: Uint8Array; mime: string; ext: string };

type ClientServeur = Awaited<ReturnType<typeof creerClientServeur>>;

// Le type vient des premiers octets du fichier, jamais de son nom ni du type
// annonce par le navigateur. L'extension (jpg, png, webp) respecte la contrainte
// photo_path de la migration 33.
export function detecterTypePhoto(o: Uint8Array): { mime: string; ext: string } | null {
  if (o.length >= 3 && o[0] === 0xff && o[1] === 0xd8 && o[2] === 0xff) {
    return { mime: "image/jpeg", ext: "jpg" };
  }
  const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  if (o.length >= 8 && png.every((b, i) => o[i] === b)) {
    return { mime: "image/png", ext: "png" };
  }
  const texte = (debut: number, fin: number) =>
    String.fromCharCode(...Array.from(o.slice(debut, fin)));
  if (o.length >= 12 && texte(0, 4) === "RIFF" && texte(8, 12) === "WEBP") {
    return { mime: "image/webp", ext: "webp" };
  }
  return null;
}

export async function verifierPhoto(
  fichier: File,
): Promise<{ ok: true; photo: PhotoVerifiee } | { ok: false; erreur: string }> {
  if (fichier.size > PHOTO_TAILLE_MAX) return { ok: false, erreur: PHOTO_MESSAGE_TAILLE };
  const octets = new Uint8Array(await fichier.arrayBuffer());
  if (octets.length > PHOTO_TAILLE_MAX) return { ok: false, erreur: PHOTO_MESSAGE_TAILLE };
  const type = detecterTypePhoto(octets);
  if (!type) return { ok: false, erreur: PHOTO_MESSAGE_FORMAT };
  return { ok: true, photo: { octets, mime: type.mime, ext: type.ext } };
}

// Depose le fichier dans {profil_id}/{horodatage}.{ext} avec la session du membre,
// puis enregistre le chemin sur son profil. Renvoie false si une etape echoue
// (le fichier depose est alors retire) : l'appelant decide s'il bloque ou non.
// ancienChemin (lu en base par l'appelant, jamais fourni par le navigateur) :
// l'ancienne photo est retiree une fois le profil mis a jour. Un echec de ce
// retrait ne bloque rien : le membre a bien sa nouvelle photo.
export async function deposerPhoto(
  supabase: ClientServeur,
  profilId: string,
  photo: PhotoVerifiee,
  ancienChemin?: string | null,
): Promise<boolean> {
  const chemin = `${profilId}/${Date.now()}.${photo.ext}`;
  const { error: erreurDepot } = await supabase.storage
    .from("photos")
    .upload(chemin, photo.octets, { contentType: photo.mime, upsert: false });
  if (erreurDepot) return false;

  const { data, error: erreurMaj } = await supabase
    .from("profils")
    .update({ photo_path: chemin })
    .eq("id", profilId)
    .select("id");
  if (erreurMaj || !data || data.length === 0) {
    await supabase.storage.from("photos").remove([chemin]);
    return false;
  }

  if (ancienChemin && ancienChemin !== chemin && ancienChemin.startsWith(`${profilId}/`)) {
    const { error: erreurRetrait } = await supabase.storage.from("photos").remove([ancienChemin]);
    if (erreurRetrait) console.error("Photo : ancien fichier non retire", erreurRetrait.message);
  }
  return true;
}
