"use client";

import Link from "next/link";
import ChampMotDePasse from "@/components/ChampMotDePasse";
import { useActionState } from "react";
import { connecter } from "./actions";
import { ETAT_INITIAL } from "./constantes";

const champ = "w-full rounded-[5px] border border-[#ccc] p-2.5 text-base";

export default function FormulaireConnexion() {
  const [etat, action, enCours] = useActionState(connecter, ETAT_INITIAL);

  return (
    <div className="px-4">
      <form
        action={action}
        className="mx-auto my-[30px] grid max-w-[400px] gap-[15px] rounded-[10px] bg-white p-[25px] text-center shadow-[0_6px_15px_rgba(0,0,0,0.1)]"
      >
        <h2 className="text-2xl font-bold">Connexion</h2>

        {etat.erreur && (
          <p className="text-center font-bold text-[red]" role="alert">
            {etat.erreur}
          </p>
        )}

        <input
          type="email"
          name="email"
          placeholder="Email"
          aria-label="Email"
          autoComplete="email"
          defaultValue={etat.email}
          required
          className={champ}
        />
        <ChampMotDePasse
          name="password"
          placeholder="Mot de passe"
          etiquette="Mot de passe"
          autoComplete="current-password"
          className={champ}
        />

        <button
          type="submit"
          disabled={enCours}
          className="cursor-pointer rounded-[5px] bg-[#FF8C00] px-5 py-3 text-base text-white transition hover:opacity-80 disabled:opacity-60"
        >
          {enCours ? "Connexion..." : "Se connecter"}
        </button>

        <p className="text-center">
          Pas encore de compte ?{" "}
          <Link href="/inscription" className="font-semibold text-primary underline">
            S&apos;inscrire
          </Link>
        </p>
      </form>
    </div>
  );
}