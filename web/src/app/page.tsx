import ActualitesRecentes from "@/components/ActualitesRecentes";
import AnnonceBande from "@/components/AnnonceBande";
import BoutonFlottant from "@/components/BoutonFlottant";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import Hero from "@/components/Hero";
import Statistiques from "@/components/Statistiques";

export default function Home() {
  // Les actualités viendront de Supabase après l'étape 1 (migrations)
  const actus: never[] = [];

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <Hero />
      <AnnonceBande />
      <main className="flex-1">
        <ActualitesRecentes actus={actus} />
        <Statistiques nbActus={actus.length} />
      </main>
      <BoutonFlottant />
      <Footer />
    </div>
  );
}