import Link from "next/link";
import { lireSession } from "@/lib/session";
import { deconnecter } from "./actionsSession";

const lienClasse = "text-white transition hover:text-accent";

export default async function Footer() {
  const { connecte } = await lireSession();

  return (
    <footer className="mt-10 bg-primary-dark text-center text-white">
      <div className="mx-auto flex max-w-[1200px] flex-col flex-wrap justify-between gap-5 px-5 py-[30px] lg:flex-row">
        <div className="flex-[1_1_200px]">
          <h3 className="mb-2.5 text-lg font-bold">CNAI-Bénin</h3>
          <p>Union, engagement et action pour la défense des aspirants.</p>
        </div>

        <div className="flex-[1_1_200px]">
          <h4 className="mb-2.5 font-bold">Liens rapides</h4>
          <ul className="list-none">
            <li className="mb-2">
              <Link href="/" className={lienClasse}>Accueil</Link>
            </li>
            <li className="mb-2">
              <Link href="/actualites" className={lienClasse}>Actualités</Link>
            </li>
            <li className="mb-2">
              <Link href="/actualites#realisations" className={lienClasse}>Réalisations</Link>
            </li>
            <li className="mb-2">
              <Link href="/petition" className={lienClasse}>Pétition</Link>
            </li>
            <li className="mb-2">
              <Link href="/apropos" className={lienClasse}>À propos</Link>
            </li>
          </ul>
        </div>

        <div className="flex-[1_1_200px]">
          <h4 className="mb-2.5 font-bold">Mon espace</h4>
          <ul className="list-none">
            {connecte ? (
              <>
                <li className="mb-2">
                  <Link href="/espace" className={lienClasse}>Mon espace</Link>
                </li>
                <li className="mb-2">
                  <Link href="/attente" className={lienClasse}>Mon statut</Link>
                </li>
                <li className="mb-2">
                  <form action={deconnecter}>
                    <button type="submit" className={`${lienClasse} cursor-pointer`}>
                      Se déconnecter
                    </button>
                  </form>
                </li>
              </>
            ) : (
              <>
                <li className="mb-2">
                  <Link href="/connexion" className={lienClasse}>Connexion</Link>
                </li>
                <li className="mb-2">
                  <Link href="/inscription" className={lienClasse}>Inscription</Link>
                </li>
              </>
            )}
          </ul>
        </div>

        <div className="flex-[1_1_200px]">
          <h4 className="mb-2.5 font-bold">Contact</h4>
          <p>Email : contact@cnai-benin.org</p>
          <p>Tél : +229 XX XX XX XX</p>
        </div>
      </div>

      <div className="bg-[#001a33] p-[15px] text-[0.9rem]">
        <p>© {new Date().getFullYear()} CNAI-Bénin. Tous droits réservés.</p>
      </div>
    </footer>
  );
}