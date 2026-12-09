"use client";

import { useActionState } from "react";
import { payer } from "./actions";
import { ETAT_INITIAL } from "./constantes";

export default function BoutonPayer({ libelle }: { libelle: string }) {
  const [etat, action, enCours] = useActionState(payer, ETAT_INITIAL);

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
        className="cursor-pointer rounded-[5px] bg-[#FF8C00] px-5 py-3 text-base text-white transition hover:opacity-80 disabled:opacity-60"
      >
        {enCours ? "Initialisation..." : libelle}
      </button>
    </form>
  );
}