import { cache } from "react";
import { creerClientServeur } from "@/lib/supabase/serveur";

export type SessionCourante = {
  connecte: boolean;
  estAdminNational: boolean;
};

// Une seule lecture par requete : Header et Footer partagent le resultat.
// Le lien Admin n'est qu'un confort d'affichage : la protection reelle reste
// la base (RLS, triggers) et la verification faite par chaque page admin.
export const lireSession = cache(async (): Promise<SessionCourante> => {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { connecte: false, estAdminNational: false };

  const { data } = await supabase
    .from("profils")
    .select("role")
    .eq("id", user.id)
    .maybeSingle();

  return { connecte: true, estAdminNational: data?.role === "admin_national" };
});
