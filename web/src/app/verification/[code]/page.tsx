import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";
export const metadata = {
  title: "Vérification de carte - CNAI-Bénin",
  robots: { index: false, follow: false },
};

const FORMAT_CODE = /^[A-HJ-NP-Z2-9]{10}$/;

const ETATS: Record<string, { titre: string; couleur: string }> = {
  valide: { titre: "Carte valide", couleur: "text-success" },
  expiree: { titre: "Carte expirée", couleur: "text-[red]" },
  suspendue: { titre: "Membre suspendu", couleur: "text-[red]" },
  revoquee: { titre: "Carte révoquée", couleur: "text-[red]" },
  invalide: { titre: "Carte non valide", couleur: "text-[red]" },
};

function formaterDate(date: string): string {
  return new Date(`${date}T00:00:00Z`).toLocaleDateString("fr-FR", { timeZone: "UTC" });
}

// Page publique ouverte par le QR de la carte. La base decide de l'etat et de
// ce qui peut etre montre (verifier_carte_membre).
export default async function Verification({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;

  let carte = null;
  let panne = false;
  if (FORMAT_CODE.test(code)) {
    const supabase = await creerClientServeur();
    const { data, error } = await supabase.rpc("verifier_carte_membre", { p_code: code });
    if (error) {
      console.error("verification", error.message);
      panne = true;
    } else {
      carte = data?.[0] ?? null;
    }
  }

  const etat = panne
    ? { titre: "Vérification momentanément indisponible", couleur: "text-[red]" }
    : carte
      ? (ETATS[carte.etat] ?? ETATS.invalide)
      : { titre: "Carte inconnue", couleur: "text-[red]" };

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Vérification de carte</h2>
        <section className="mt-5 rounded-[10px] border border-[#ccc] bg-white p-5 text-center">
          <p className={`text-2xl font-bold ${etat.couleur}`}>{etat.titre}</p>
          {carte?.membre_nom && (
            <>
              <p className="mt-4 text-[1.3rem] font-semibold">
                {carte.membre_nom} {carte.membre_prenom}
              </p>
              <p className="my-2.5">
                <strong>Matricule :</strong> {carte.membre_matricule}
              </p>
              <p className="my-2.5">
                <strong>Département :</strong> {carte.departement_nom}
              </p>
              {carte.valable_jusqu && (
                <p className="my-2.5">
                  <strong>Adhésion valable jusqu&apos;au :</strong> {formaterDate(carte.valable_jusqu)}
                </p>
              )}
            </>
          )}
        </section>
      </main>
      <Footer />
    </div>
  );
}
