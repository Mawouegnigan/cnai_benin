"use client";

import { useActionState } from "react";
import { ETAT_INITIAL } from "../constantes";
import { simuler } from "./actions";

export default function BoutonSimuler() {
  const [etat, action, enCours] = useActionState(simuler, ETAT_INITIAL);

  return (
    <form action={action} className="mt-5 grid gap-[15px] text-center">
      {etat.erreur && (
        <p className="text-center font-bold text-[red]" role="alert">
          {etat.erreur}
        </p>
      )}
      <button
        type="submit"
        disabled={enCours}
        className="cursor-pointer rounded-[5px] bg-primary px-5 py-3 text-base text-white transition hover:opacity-80 disabled:opacity-60"
      >
        {enCours ? "Simulation en cours..." : "Simuler la confirmation du paiement"}
      </button>
    </form>
  );
}