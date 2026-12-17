"use client";

import { useActionState } from "react";
import { renouvelerCarte, type EtatRenouvellement } from "./actions";

const ETAT_INITIAL: EtatRenouvellement = { erreur: null };

export default function BoutonRenouvellement() {
  const [etat, action, enCours] = useActionState(renouvelerCarte, ETAT_INITIAL);

  return (
    <form action={action} className="mt-3">
      <button
        type="submit"
        disabled={enCours}
        className="rounded-md bg-primary px-[25px] py-3 text-white disabled:opacity-60"
      >
        {enCours ? "Renouvellement en cours..." : "Renouveler ma carte"}
      </button>
      {etat.erreur && (
        <p role="alert" className="mt-2 font-bold text-[red]">
          {etat.erreur}
        </p>
      )}
    </form>
  );
}
