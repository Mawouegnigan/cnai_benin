import { NextResponse } from "next/server";
import {
  ErreurQuittanceService,
  obtenirLienQuittance,
} from "@/lib/supabase/service";

export const dynamic = "force-dynamic";

const STATUTS: Record<string, number> = {
  identifiant: 400,
  introuvable: 404,
  sans_membre: 422,
};

function reponseTexte(message: string, statut: number) {
  return new NextResponse(message, {
    status: statut,
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

// GET /espace/quittance?id=<uuid> : verifie l'acces (RLS, session du membre),
// genere le PDF si besoin, puis redirige vers un lien signe d'une minute.
export async function GET(requete: Request) {
  const id = new URL(requete.url).searchParams.get("id") ?? "";

  try {
    const lien = await obtenirLienQuittance(id);
    const reponse = NextResponse.redirect(lien, 302);
    reponse.headers.set("Cache-Control", "no-store");
    return reponse;
  } catch (erreur) {
    if (erreur instanceof ErreurQuittanceService) {
      const statut = STATUTS[erreur.code] ?? 500;
      if (statut === 500) console.error("quittance", erreur.code, erreur.message);
      return reponseTexte(erreur.message, statut);
    }
    console.error("quittance", erreur instanceof Error ? erreur.message : erreur);
    return reponseTexte("Quittance indisponible pour le moment.", 500);
  }
}
