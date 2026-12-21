import { NextResponse } from "next/server";
import {
  construireCarteMembre,
  ErreurCarteService,
  type CodeErreurCarte,
} from "@/lib/carte-service";

export const dynamic = "force-dynamic";

const STATUTS: Record<CodeErreurCarte, number> = {
  connexion: 401,
  sans_profil: 422,
  non_valide: 403,
  incomplet: 422,
  sans_adhesion: 422,
  expiree: 422,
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

// Adresse imprimee dans le QR. En production elle doit venir de la
// configuration, jamais de la requete ; en local, l'origine de la requete suffit.
function adresseSite(requete: Request): string {
  const configuree = process.env.NEXT_PUBLIC_APP_URL?.replace(/\/+$/, "");
  if (configuree) return configuree;
  if (process.env.NODE_ENV !== "production") return new URL(requete.url).origin;
  throw new Error("NEXT_PUBLIC_APP_URL manquante");
}

// GET /espace/carte : genere a la volee la carte du membre connecte.
export async function GET(requete: Request) {
  try {
    const { pdf, matricule } = await construireCarteMembre(adresseSite(requete));
    return new NextResponse(new Uint8Array(pdf), {
      headers: {
        "Content-Type": "application/pdf",
        "Content-Disposition": `inline; filename="carte-${matricule.replace(/[^A-Za-z0-9-]/g, "")}.pdf"`,
        "Cache-Control": "private, no-store",
      },
    });
  } catch (erreur) {
    if (erreur instanceof ErreurCarteService) {
      return reponseTexte(erreur.message, STATUTS[erreur.code]);
    }
    console.error("carte", erreur instanceof Error ? erreur.message : erreur);
    return reponseTexte("Carte indisponible pour le moment.", 500);
  }
}
