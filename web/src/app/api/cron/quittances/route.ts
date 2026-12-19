import { timingSafeEqual } from "node:crypto";
import { NextResponse } from "next/server";
import { rattraperEnvoisQuittance } from "@/lib/supabase/service";

// Rattrapage quotidien des e-mails de quittance (appele par Vercel Cron).
// Il ne traite que les lignes restees en_attente, echouees ou bloquees en_cours.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const LIMITE = 25;

// Vercel Cron envoie "Authorization: Bearer <CRON_SECRET>" quand la variable existe.
function autorise(requete: Request, secret: string): boolean {
  const recu = Buffer.from(requete.headers.get("authorization") ?? "");
  const attendu = Buffer.from(`Bearer ${secret}`);
  return recu.length === attendu.length && timingSafeEqual(recu, attendu);
}

export async function GET(requete: Request) {
  const secret = process.env.CRON_SECRET;
  if (!secret) {
    console.error("Cron quittances : CRON_SECRET manquant");
    return NextResponse.json(
      { erreur: "Configuration manquante." },
      { status: 500 },
    );
  }
  if (!autorise(requete, secret)) {
    return NextResponse.json({ erreur: "Non autorise." }, { status: 401 });
  }

  try {
    const bilan = await rattraperEnvoisQuittance(LIMITE);
    return NextResponse.json(bilan);
  } catch (e) {
    console.error("Cron quittances : echec", e);
    return NextResponse.json(
      { erreur: "Echec du rattrapage." },
      { status: 500 },
    );
  }
}
