import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import RedirectionDiffere from "./RedirectionDiffere";

export const dynamic = "force-dynamic";
export const metadata = { title: "Paiement en cours - CNAI-Bénin" };

export default async function PageChargement() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6 text-center">
        <div className="mt-16">
          <h2 className="text-2xl font-bold">Transaction Mobile Money</h2>
          <div
            className="mx-auto my-5 h-[70px] w-[70px] animate-spin rounded-full border-[6px] border-gray-200 border-t-accent"
            role="status"
            aria-label="Validation en cours"
          />
          <p className="text-[1.1rem]">Validation en cours...</p>
        </div>
        <RedirectionDiffere cible="/paiement/statut" delaiMs={4000} />
      </main>
      <Footer />
    </div>
  );
}