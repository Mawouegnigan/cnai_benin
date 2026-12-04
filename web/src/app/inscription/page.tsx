import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import FormulaireInscription from "./FormulaireInscription";

export const metadata = { title: "Inscription - CNAI-Bénin" };

export default async function PageInscription() {
  const supabase = await creerClientServeur();
  const [resDepartements, resCommunes] = await Promise.all([
    supabase.from("departements").select("id, nom").order("nom", { ascending: true }),
    supabase.from("communes").select("id, departement_id, nom").order("nom", { ascending: true }),
  ]);

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <FormulaireInscription
          departements={resDepartements.data ?? []}
          communes={resCommunes.data ?? []}
        />
      </main>
      <Footer />
    </div>
  );
}