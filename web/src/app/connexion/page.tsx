import Footer from "@/components/Footer";
import Header from "@/components/Header";
import FormulaireConnexion from "./FormulaireConnexion";

export const metadata = { title: "Connexion - CNAI-Bénin" };

export default function PageConnexion() {
  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <FormulaireConnexion />
      </main>
      <Footer />
    </div>
  );
}