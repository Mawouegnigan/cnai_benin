"use server";

import { redirect } from "next/navigation";
import { lirePetitionActive } from "@/lib/petition";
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

  const lecture = await lirePetitionActive();
  if (!lecture.ok) {
    return refus(
      "L'inscription est momentanément indisponible. Veuillez réessayer dans quelques instants.",
    );
  }
  const petition = lecture.petition;
  if (petition) {
    if (texte(formData, "petition_id") !== String(petition.id)) {
      return refus(
        "La pétition a été mise à jour. Veuillez recharger la page, relire la pétition puis la signer.",
      );
    }
    if (formData.get("petition_signee") !== "on") {
      return refus("Pour vous inscrire, vous devez signer la pétition.");
    }
  }

  const { error } = await supabase.auth.signUp({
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
        ...(petition ? { petition_id: petition.id } : {}),
      },
    },
  });

  if (error) {
    return refus(
      "Nous n'avons pas pu finaliser votre inscription avec ces informations. Veuillez vérifier votre adresse e-mail et votre numéro de téléphone. Si vous avez déjà un compte, vous pouvez vous connecter.",
    );
  }

  redirect("/attente");
}