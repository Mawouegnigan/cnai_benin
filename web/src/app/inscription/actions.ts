"use server";

import { redirect } from "next/navigation";
import { reglement } from "@/contenu/textes/reglement";
import { statuts } from "@/contenu/textes/statuts";
import { deposerPhoto, verifierPhoto, type PhotoVerifiee } from "@/lib/photo";
import { creerClientServeur } from "@/lib/supabase/serveur";
import { PROFESSIONS, type EtatInscription } from "./constantes";

function texte(formData: FormData, nom: string): string {
  const v = formData.get(nom);
  return typeof v === "string" ? v.trim() : "";
}

export async function inscrire(
  _etat: EtatInscription,
  formData: FormData,
): Promise<EtatInscription> {
  const nom = texte(formData, "nom");
  const prenom = texte(formData, "prenom");
  const email = texte(formData, "email");
  const telephone = texte(formData, "telephone");
  const departement = texte(formData, "departement");
  const commune = texte(formData, "commune");
  const etablissement = texte(formData, "etablissement");
  const profession = texte(formData, "profession");
  const motDePasse = String(formData.get("password") ?? "");
  const confirmation = String(formData.get("confirm") ?? "");

  const valeurs = { nom, prenom, email, telephone, departement, commune, etablissement, profession };
  const refus = (erreur: string): EtatInscription => ({ erreur, valeurs });

  if (!nom || !prenom || !email || !telephone || !departement || !commune || !etablissement || !profession) {
    return refus("Veuillez remplir tous les champs.");
  }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return refus("Email invalide.");
  }

  const departementId = Number(departement);
  const communeId = Number(commune);
  if (!Number.isInteger(departementId) || !Number.isInteger(communeId)) {
    return refus("Ville invalide.");
  }

  const supabase = await creerClientServeur();
  const { data: communeTrouvee } = await supabase
    .from("communes")
    .select("id")
    .eq("id", communeId)
    .eq("departement_id", departementId)
    .maybeSingle();
  if (!communeTrouvee) {
    return refus("Ville invalide.");
  }

  if (!(PROFESSIONS as readonly string[]).includes(profession)) {
    return refus("Profession invalide.");
  }
  if (!/^01[0-9]{8}$/.test(telephone)) {
    return refus("Téléphone invalide (ex: 0112345678).");
  }
  if (motDePasse.length < 6) {
    return refus("Mot de passe trop court (min 6 caractères).");
  }
  if (motDePasse !== confirmation) {
    return refus("Les mots de passe ne correspondent pas.");
  }

  if (formData.get("acceptation_statuts") !== "on" || formData.get("acceptation_reglement") !== "on") {
    return refus(
      "Pour vous inscrire, vous devez lire puis accepter les statuts et le règlement intérieur.",
    );
  }
  if (
    texte(formData, "statuts_version") !== statuts.version ||
    texte(formData, "reglement_version") !== reglement.version
  ) {
    return refus(
      "Les textes ont été mis à jour. Veuillez recharger la page, les relire puis les accepter.",
    );
  }

  // Photo facultative : controlee avant de creer le compte (type reel et taille).
  // Un navigateur ne peut pas conserver un fichier apres un refus : on le dit.
  const brut = formData.get("photo");
  let photo: PhotoVerifiee | null = null;
  if (brut instanceof File && brut.size > 0) {
    const controle = await verifierPhoto(brut);
    if (!controle.ok) {
      return refus(`${controle.erreur} Choisissez-la de nouveau, ou laissez ce champ vide.`);
    }
    photo = controle.photo;
  }

  const { data, error } = await supabase.auth.signUp({
    email,
    password: motDePasse,
    options: {
      data: {
        inscription: "true",
        nom,
        prenom,
        telephone,
        profession,
        etablissement,
        departement_id: departementId,
        commune_id: communeId,
        statuts_version: statuts.version,
        reglement_version: reglement.version,
      },
    },
  });

  if (error) {
    return refus(
      "Nous n'avons pas pu finaliser votre inscription avec ces informations. Veuillez vérifier votre adresse e-mail et votre numéro de téléphone. Si vous avez déjà un compte, vous pouvez vous connecter.",
    );
  }

  // Un echec du depot ne bloque pas l'inscription : la photo est facultative.
  if (photo && data.session && data.user) {
    await deposerPhoto(supabase, data.user.id, photo);
  }

  redirect("/paiement");
}