"use server";

import { redirect } from "next/navigation";
import { creerClientServeur } from "@/lib/supabase/serveur";
import type { EtatConnexion } from "./constantes";

export async function connecter(
  _etat: EtatConnexion,
  formData: FormData,
): Promise<EtatConnexion> {
  const emailBrut = formData.get("email");
  const email = typeof emailBrut === "string" ? emailBrut.trim() : "";
  const motDePasse = String(formData.get("password") ?? "");

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !motDePasse) {
    return { erreur: "Veuillez remplir correctement tous les champs.", email };
  }

  const supabase = await creerClientServeur();
  const { error } = await supabase.auth.signInWithPassword({
    email,
    password: motDePasse,
  });

  if (error) {
    if (error.status === 429) {
      return { erreur: "Trop de tentatives. Réessayez dans quelques minutes.", email };
    }
    return { erreur: "Email ou mot de passe incorrect.", email };
  }

  redirect("/attente");
}