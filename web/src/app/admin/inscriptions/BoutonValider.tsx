"use client";

import { useActionState } from "react";
import { validerInscription } from "./actions";
import { ETAT_INITIAL } from "./constantes";

export default function BoutonValider({
  profilId,
  nomComplet,
}: {
  profilId: string;
  nomComplet: string;
}) {
  const [etat, action, enCours] = useActionState(validerInscription, ETAT_INITIAL);

  return (
    <form
      action={action}
      onSubmit={(e) => {
        if (!window.confirm(`Valider l'inscription de ${nomComplet} ?`)) {
          e.preventDefault();
        }
      }}
      className="grid gap-1"
    >
      <input type="hidden" name="profil_id" value={profilId} />
      {etat.erreur && (
        <p className="font-bold text-[red]" role="alert">
          {etat.erreur}
        </p>
      )}
      <button
        type="submit"
        disabled={enCours}
        className="cursor-pointer rounded-[5px] bg-success px-3 py-2 text-sm text-white transition hover:opacity-80 disabled:opacity-60"
      >
        {enCours ? "Validation..." : "Valider"}
      </button>
    </form>
  );
}
