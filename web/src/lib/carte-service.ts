import { creerClientServeur } from "./supabase/serveur";
import { genererCartePdf } from "./carte-pdf";
import { preparerPhotoCarte } from "./carte-photo";

// Construit la carte du membre connecte. Toutes les lectures passent par sa
// SESSION (RLS), sans service_role. Le PDF n'est jamais stocke.

export type CodeErreurCarte =
  | "connexion"
  | "sans_profil"
  | "non_valide"
  | "incomplet"
  | "sans_adhesion"
  | "expiree";

export class ErreurCarteService extends Error {
  constructor(
    readonly code: CodeErreurCarte,
    message: string,
  ) {
    super(message);
    this.name = "ErreurCarteService";
  }
}

// Date du jour au Benin (AAAA-MM-JJ), comme dans verifier_carte_membre.
function aujourdhui(): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Porto-Novo" }).format(new Date());
}

type Client = Awaited<ReturnType<typeof creerClientServeur>>;

async function chargerPhoto(supabase: Client, chemin: string | null): Promise<Uint8Array | null> {
  if (!chemin) return null;
  const url = supabase.storage.from("photos").getPublicUrl(chemin).data.publicUrl;
  try {
    const reponse = await fetch(url, { cache: "no-store", signal: AbortSignal.timeout(5000) });
    if (!reponse.ok) {
      console.error("carte: photo non telechargee, statut", reponse.status);
      return null;
    }
    const photo = await preparerPhotoCarte(new Uint8Array(await reponse.arrayBuffer()));
    if (!photo) console.error("carte: photo illisible");
    return photo;
  } catch (erreur) {
    console.error("carte: photo", erreur instanceof Error ? erreur.message : erreur);
    return null;
  }
}

export async function construireCarteMembre(
  adresseSite: string,
): Promise<{ pdf: Uint8Array; matricule: string }> {
  const supabase = await creerClientServeur();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) {
    throw new ErreurCarteService("connexion", "Connectez-vous pour obtenir votre carte.");
  }

  const { data: profil, error: erreurProfil } = await supabase
    .from("profils")
    .select("nom, prenom, matricule, statut, departement_id, photo_path")
    .eq("id", user.id)
    .maybeSingle();
  if (erreurProfil) throw new Error(`lecture du profil : ${erreurProfil.message}`);
  if (!profil) {
    throw new ErreurCarteService("sans_profil", "Aucun profil de membre n'est associé à ce compte.");
  }
  if (profil.statut !== "valide") {
    throw new ErreurCarteService("non_valide", "La carte est réservée aux membres validés.");
  }
  if (!profil.matricule) {
    throw new ErreurCarteService("incomplet", "Votre matricule n'est pas encore attribué.");
  }

  const { data: adhesion, error: erreurAdhesion } = await supabase
    .from("adhesions")
    .select("date_debut, date_fin, paiement_id")
    .eq("profil_id", user.id)
    .order("date_fin", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (erreurAdhesion) throw new Error(`lecture de l'adhesion : ${erreurAdhesion.message}`);
  if (!adhesion) {
    throw new ErreurCarteService("sans_adhesion", "Aucune adhésion n'est enregistrée à votre nom.");
  }
  if (adhesion.date_fin < aujourdhui()) {
    throw new ErreurCarteService(
      "expiree",
      "Votre adhésion a expiré. Renouvelez-la pour obtenir une carte à jour.",
    );
  }

  // Sans preuve d'un paiement reel, la carte porte la mention SIMULATION.
  let modeSimulation = true;
  if (adhesion.paiement_id) {
    const { data: paiement, error } = await supabase
      .from("paiements")
      .select("mode_simulation")
      .eq("id", adhesion.paiement_id)
      .maybeSingle();
    if (error) throw new Error(`lecture du paiement : ${error.message}`);
    if (!paiement) console.error("carte: paiement de l'adhesion introuvable");
    modeSimulation = paiement?.mode_simulation !== false;
  } else {
    console.error("carte: adhesion sans paiement associe");
  }

  const { data: departement, error: erreurDepartement } = await supabase
    .from("departements")
    .select("nom")
    .eq("id", profil.departement_id)
    .maybeSingle();
  if (erreurDepartement) throw new Error(`lecture du departement : ${erreurDepartement.message}`);
  if (!departement) throw new Error("departement introuvable");

  // Le code n'est cree qu'une fois toutes les conditions remplies.
  const { data: code, error: erreurCode } = await supabase.rpc("obtenir_carte_membre");
  if (erreurCode || !code) {
    throw new Error(`code de carte : ${erreurCode?.message ?? "vide"}`);
  }

  const pdf = await genererCartePdf({
    nom: profil.nom,
    prenom: profil.prenom,
    matricule: profil.matricule,
    departement: departement.nom,
    dateDebut: adhesion.date_debut,
    dateFin: adhesion.date_fin,
    code,
    urlVerification: `${adresseSite}/verification/${code}`,
    photoJpeg: await chargerPhoto(supabase, profil.photo_path),
    modeSimulation,
  });

  return { pdf, matricule: profil.matricule };
}
