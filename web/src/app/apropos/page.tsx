import type { Metadata } from "next";
import Link from "next/link";
import Footer from "@/components/Footer";
import Header from "@/components/Header";

export const metadata: Metadata = {
  title: "À propos",
};

const lienBouton =
  "inline-block rounded-lg bg-primary px-5 py-3 font-semibold text-white transition duration-300 hover:-translate-y-0.5 hover:bg-primary-dark";

export default function PageAPropos() {
  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">
        <section className="mx-auto max-w-3xl px-4 py-12">
          <h1 className="text-3xl font-bold text-primary">
            À propos du CNAI-Bénin
          </h1>
          <p className="mt-4 text-lg text-gray-700">
            Un creuset engagé pour la défense des intérêts des Aspirants au
            Bénin. Une organisation structurée, dynamique et tournée vers
            l’action collective.
          </p>

          <h2 className="mt-10 text-2xl font-semibold text-primary">
            Qui sommes-nous ?
          </h2>
          <p className="mt-4 text-gray-700">
            Le CNAI-Bénin est une organisation composée de membres engagés pour
            la valorisation, la défense et l’accompagnement des Aspirants.
          </p>
          <p className="mt-4 text-gray-700">
            Il est dirigé par un comité de gestion qui assure la coordination
            des activités et la mise en œuvre des actions.
          </p>
          <p className="mt-4 text-gray-700">
            L’organisation tient régulièrement des assemblées ordinaires afin de
            définir les orientations stratégiques et renforcer la cohésion
            entre ses membres.
          </p>

          <div className="mt-10 flex flex-wrap gap-4">
            <Link href="/inscription" className={lienBouton}>
              Rejoindre le CNAI-Bénin
            </Link>
            <Link href="/actualites" className={lienBouton}>
              Voir les actualités
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
