import type { Metadata } from "next";
import Link from "next/link";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { lireSession } from "@/lib/session";
import { creerClientServeur } from "@/lib/supabase/serveur";
import BoutonSigner from "./BoutonSigner";

export const dynamic = "force-dynamic";
export const metadata: Metadata = {
  title: "Pétition",
};

const lienBouton =
  "inline-block rounded-lg bg-primary px-5 py-3 font-semibold text-white transition duration-300 hover:-translate-y-0.5 hover:bg-primary-dark";

// Liste blanche : seule une de ces deux valeurs peut etre affichee.
const BANDEAUX = {
  signee: "Merci : votre signature a été enregistrée.",
  deja: "Vous avez déjà signé cette pétition.",
} as const;

function formaterDate(iso: string): string {
  return new Date(iso).toLocaleDateString("fr-FR", {
    timeZone: "Africa/Porto-Novo",
  });
}

function libelleSignatures(nombre: number): string {
  return nombre > 1 ? `${nombre} signatures` : `${nombre} signature`;
}

export default async function PagePetition({
  searchParams,
}: {
  searchParams: Promise<{ resultat?: string | string[] }>;
}) {
  const { resultat } = await searchParams;
  const bandeau =
    resultat === "signee" || resultat === "deja" ? BANDEAUX[resultat] : null;

  const { connecte } = await lireSession();
  const supabase = await creerClientServeur();
  const { data, error } = await supabase.rpc("petitions_publiques");
  if (error) {
    console.error("Erreur inattendue (petitions) :", error.code ?? "inconnue");
  }
  const petitions = data ?? [];

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <section className="mx-auto max-w-3xl px-4 py-12">
          <h1 className="text-3xl font-bold text-primary">Pétition</h1>
          {bandeau && (
            <p className="mt-4 font-bold text-success" role="status">
              {bandeau}
            </p>
          )}
          {error ? (
            <p className="mt-4 font-bold text-[red]">
              Impossible d&apos;afficher les pétitions pour le moment. Veuillez réessayer plus tard.
            </p>
          ) : petitions.length === 0 ? (
            <p className="mt-4 text-lg text-gray-700">
              Aucune pétition en cours pour le moment.
            </p>
          ) : (
            petitions.map((p) => (
              <article
                key={p.id}
                className="mt-8 rounded-[10px] border border-[#ccc] bg-white p-5"
              >
                <h2 className="text-2xl font-semibold text-primary">{p.titre}</h2>
                <small className="mt-1 block text-[#888]">
                  Publiée le {formaterDate(p.publiee_le)} ·{" "}
                  {libelleSignatures(p.nb_signatures)}
                </small>
                <p className="mt-4 whitespace-pre-line text-gray-700">{p.texte}</p>
                <div className="mt-5">
                  {p.signee ? (
                    <p className="font-bold text-success">
                      Vous avez signé cette pétition.
                    </p>
                  ) : !p.active ? (
                    <p className="font-bold text-gray-500">
                      Cette pétition est close.
                    </p>
                  ) : connecte ? (
                    <BoutonSigner petitionId={p.id} titre={p.titre} />
                  ) : (
                    <>
                      <p className="mb-3 text-gray-700">
                        Pour signer, vous devez avoir un compte.
                      </p>
                      <div className="flex flex-wrap gap-4">
                        <Link href="/connexion" className={lienBouton}>
                          Se connecter
                        </Link>
                        <Link href="/inscription" className={lienBouton}>
                          S&apos;inscrire
                        </Link>
                      </div>
                    </>
                  )}
                </div>
              </article>
            ))
          )}
        </section>
      </main>
      <Footer />
    </div>
  );
}
