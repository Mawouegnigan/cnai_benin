"use client";

import Link from "next/link";
import { useState } from "react";
import { deconnecter } from "./actionsSession";

const lienClasse =
  "block rounded px-2.5 py-3 text-white transition hover:bg-white/15 lg:py-1.5";
const sousLienClasse =
  "block whitespace-nowrap px-3 py-2 text-white hover:bg-primary-dark lg:text-primary lg:hover:bg-primary lg:hover:text-white";
const listeDeroulanteClasse =
  "min-w-[180px] list-none flex-col bg-[#0050a0] py-2 lg:absolute lg:right-0 lg:top-full lg:z-[999] lg:hidden lg:rounded lg:bg-white lg:shadow-lg lg:group-focus-within:block lg:group-hover:block";

export default function MenuEntete({
  connecte,
  estAdminNational,
}: {
  connecte: boolean;
  estAdminNational: boolean;
}) {
  const [ouvert, setOuvert] = useState(false);
  const [profilOuvert, setProfilOuvert] = useState(false);
  const [adminOuvert, setAdminOuvert] = useState(false);

  return (
    <nav className="relative z-50 flex flex-col items-center bg-primary px-5 py-[15px] text-center lg:flex-row lg:justify-between lg:text-left">
      <Link href="/" className="mb-2.5 font-bold text-white lg:mb-0">
        CNAI-Bénin
      </Link>

      <button
        type="button"
        className="text-2xl text-white lg:hidden"
        aria-label="Ouvrir le menu"
        aria-expanded={ouvert}
        onClick={() => setOuvert(!ouvert)}
      >
        ☰
      </button>

      <ul
        className={`${
          ouvert ? "flex" : "hidden"
        } w-full list-none flex-col lg:flex lg:w-auto lg:flex-row lg:items-center lg:gap-[15px]`}
      >
        <li>
          <Link href="/" className={lienClasse}>
            Accueil
          </Link>
        </li>
        <li>
          <Link href="/actualites" className={lienClasse}>
            Actualités
          </Link>
        </li>
        <li>
          <Link href="/actualites#realisations" className={lienClasse}>
            Réalisations
          </Link>
        </li>
        <li>
          <Link href="/apropos" className={lienClasse}>
            À propos
          </Link>
        </li>
        <li>
          <Link href="/textes" className={lienClasse}>
            Textes
          </Link>
        </li>

        {estAdminNational && (
          <li className="group relative">
            <button
              type="button"
              className={`${lienClasse} w-full`}
              aria-expanded={adminOuvert}
              onClick={() => {
                setAdminOuvert(!adminOuvert);
                setProfilOuvert(false);
              }}
            >
              Admin ⬇
            </button>
            <ul
              className={`${
                adminOuvert ? "flex" : "hidden"
              } ${listeDeroulanteClasse}`}
            >
              <li>
                <Link href="/admin/inscriptions" className={sousLienClasse}>
                  Inscriptions
                </Link>
              </li>
              <li>
                <Link href="/admin/membres-statut" className={sousLienClasse}>
                  Statut des membres
                </Link>
              </li>
            </ul>
          </li>
        )}

        <li className="group relative">
          <button
            type="button"
            className={`${lienClasse} w-full`}
            aria-expanded={profilOuvert}
            onClick={() => {
              setProfilOuvert(!profilOuvert);
              setAdminOuvert(false);
            }}
          >
            Profil ⬇
          </button>
          <ul
            className={`${
              profilOuvert ? "flex" : "hidden"
            } ${listeDeroulanteClasse}`}
          >
            {connecte ? (
              <>
                <li>
                  <Link href="/espace" className={sousLienClasse}>
                    Mon espace
                  </Link>
                </li>
                <li>
                  <Link href="/attente" className={sousLienClasse}>
                    Mon statut
                  </Link>
                </li>
                <li>
                  <form action={deconnecter}>
                    <button
                      type="submit"
                      className={`${sousLienClasse} w-full cursor-pointer text-left`}
                    >
                      Se déconnecter
                    </button>
                  </form>
                </li>
              </>
            ) : (
              <>
                <li>
                  <Link href="/inscription" className={sousLienClasse}>
                    S&apos;inscrire
                  </Link>
                </li>
                <li>
                  <Link href="/connexion" className={sousLienClasse}>
                    Se connecter
                  </Link>
                </li>
              </>
            )}
          </ul>
        </li>
      </ul>
    </nav>
  );
}
