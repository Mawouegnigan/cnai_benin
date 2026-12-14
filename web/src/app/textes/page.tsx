import type { Metadata } from "next";
import Link from "next/link";
import ContenuTexte from "@/components/ContenuTexte";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { reglement } from "@/contenu/textes/reglement";
import { statuts } from "@/contenu/textes/statuts";

export const metadata: Metadata = {
  title: "Textes officiels",
};

const textes = [statuts, reglement];

export default function PageTextes() {
  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <div className="mx-auto max-w-3xl px-4 py-12">
          <h1 className="text-3xl font-bold text-primary">Textes officiels</h1>
          <p className="mt-4 text-lg text-gray-700">
            Les statuts et le règlement intérieur du CNAI-Bénin, adoptés par le
            Congrès à Golo-Djigbé le 24 mai 2025. Ils sont reproduits tels
            qu’adoptés.
          </p>

          <nav aria-label="Sommaire" className="mt-6 flex flex-wrap gap-4">
            {textes.map((texte) => (
              <Link
                key={texte.id}
                href={`#${texte.id}`}
                className="font-semibold text-primary underline hover:text-primary-dark"
              >
                {texte.titre}
              </Link>
            ))}
          </nav>

          {textes.map((texte) => (
            <section key={texte.id} id={texte.id} className="mt-12 scroll-mt-24">
              <h2 className="text-2xl font-semibold text-primary">
                {texte.titre}
              </h2>
              <p className="mt-1 text-sm text-gray-600">
                {texte.organisation} · Adopté à {texte.lieu} le{" "}
                {texte.adoptionLe} · Version {texte.version}
              </p>
              <div className="mt-6">
                <ContenuTexte texte={texte} />
              </div>
            </section>
          ))}
        </div>
      </main>
      <Footer />
    </div>
  );
}
