import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { lirePetitionActive } from "@/lib/petition";
import { creerClientServeur } from "@/lib/supabase/serveur";
import FormulaireInscription from "./FormulaireInscription";

export const metadata = { title: "Inscription - CNAI-Bénin" };

export default async function PageInscription() {
  const supabase = await creerClientServeur();
  const [resDepartements, resCommunes, resMontant] = await Promise.all([
    supabase.from("departements").select("id, nom").order("nom", { ascending: true }),
    supabase.from("communes").select("id, departement_id, nom").order("nom", { ascending: true }),
    supabase.from("parametres").select("valeur").eq("cle", "montant_inscription_fcfa").maybeSingle(),
  ]);

  const valeurMontant = resMontant.data?.valeur;
  const montantFcfa =
    typeof valeurMontant === "number" && Number.isInteger(valeurMontant) && valeurMontant > 0
      ? valeurMontant
      : null;

  const lecturePetition = await lirePetitionActive();
  const petition = lecturePetition.ok ? lecturePetition.petition : null;

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <FormulaireInscription
          departements={resDepartements.data ?? []}
          communes={resCommunes.data ?? []}
          montantFcfa={montantFcfa}
          petition={petition}
        />
      </main>
      <Footer />
    </div>
  );
}