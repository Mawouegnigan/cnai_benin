"use client";

import { useActionState } from "react";
import { signerPetition } from "./actions";
import { ETAT_INITIAL } from "./constantes";

export default function BoutonSigner({
  petitionId,
  titre,
}: {
  petitionId: number;
  titre: string;
}) {
  const [etat, action, enCours] = useActionState(signerPetition, ETAT_INITIAL);

  return (
    <form
      action={action}
      onSubmit={(e) => {
        if (!window.confirm(`Signer la pétition « ${titre} » avec votre nom ?`)) {
          e.preventDefault();
        }
      }}
      className="grid gap-2"
    >
      <input type="hidden" name="petition_id" value={petitionId} />
      {etat.erreur && (
        <p className="font-bold text-[red]" role="alert">
          {etat.erreur}
        </p>
      )}
      <button
        type="submit"
        disabled={enCours}
        className="cursor-pointer rounded-lg bg-primary px-5 py-3 font-semibold text-white transition hover:bg-primary-dark disabled:opacity-60"
      >
        {enCours ? "Signature..." : "Signer la pétition"}
      </button>
    </form>
  );
}
