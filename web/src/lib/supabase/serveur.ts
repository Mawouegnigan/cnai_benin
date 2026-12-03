import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import type { Database } from "@/lib/types";

export async function creerClientServeur() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const cle = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

  if (!url || !cle) {
    throw new Error(
      "Variables manquantes : NEXT_PUBLIC_SUPABASE_URL et NEXT_PUBLIC_SUPABASE_ANON_KEY doivent etre definies dans web/.env.local",
    );
  }

  const magasinCookies = await cookies();

  return createServerClient<Database>(url, cle, {
    cookies: {
      getAll() {
        return magasinCookies.getAll();
      },
      setAll(cookiesAEcrire) {
        try {
          cookiesAEcrire.forEach(({ name, value, options }) =>
            magasinCookies.set(name, value, options),
          );
        } catch {
          // Appel depuis un composant serveur de page : Next interdit
          // d'ecrire un cookie ici. Sans effet pour la lecture publique.
        }
      },
    },
  });
}