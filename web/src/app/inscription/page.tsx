import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import FormulaireInscription from "./FormulaireInscription";

export const metadata = { title: "Inscription - CNAI-Bénin" };

export default async function PageInscription() {
  const supabase = await creerClientServeur();
    const [resDepartements, resCommunes, resMontant, resCotisation] = await Promise.all([
    supabase.from("departements").select("id, nom").order("nom", { ascending: true }),
    supabase.from("communes").select("id, departement_id, nom").order("nom", { ascending: true }),
    supabase.from("parametres").select("valeur").eq("cle", "montant_inscription_fcfa").maybeSingle(),
    supabase.from("parametres").select("valeur").eq("cle", "cotisation_mensuelle_fcfa").maybeSingle(),
  ]);

    const lireMontant = (v: unknown) =>
    typeof v === "number" && Number.isInteger(v) && v > 0 ? v : null;
    const adhesionFcfa = lireMontant(resMontant.data?.valeur);
    const cotisationFcfa = lireMontant(resCotisation.data?.valeur);

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <FormulaireInscription
          departements={resDepartements.data ?? []}
          communes={resCommunes.data ?? []}
                    adhesionFcfa={adhesionFcfa}
          cotisationFcfa={cotisationFcfa}
        />
      </main>
      <Footer />
    </div>
  );
}