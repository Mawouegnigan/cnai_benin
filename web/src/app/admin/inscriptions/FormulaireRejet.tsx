"use client";

import { useActionState } from "react";
import { rejeterInscription } from "./actions";
import { ETAT_INITIAL } from "./constantes";

export default function FormulaireRejet({
  profilId,
  nomComplet,
}: {
  profilId: string;
  nomComplet: string;
}) {
  const [etat, action, enCours] = useActionState(rejeterInscription, ETAT_INITIAL);

  return (
    <details open={etat.erreur !== null}>
      <summary className="cursor-pointer text-sm font-bold">Rejeter</summary>
      <form
        action={action}
        onSubmit={(e) => {
          if (!window.confirm(`Rejeter l'inscription de ${nomComplet} ?`)) {
            e.preventDefault();
          }
        }}
        className="mt-2 grid gap-2"
      >
        <input type="hidden" name="profil_id" value={profilId} />
        <label className="text-sm" htmlFor={`motif-${profilId}`}>
          Motif du rejet (obligatoire)
        </label>
        <textarea
          id={`motif-${profilId}`}
          name="motif"
          required
          minLength={5}
          maxLength={500}
          rows={3}
          className="rounded-[5px] border border-gray-400 p-2 text-sm"
        />
        {etat.erreur && (
          <p className="font-bold text-[red]" role="alert">
            {etat.erreur}
          </p>
        )}
        <button
          type="submit"
          disabled={enCours}
          className="cursor-pointer rounded-[5px] bg-[#FF8C00] px-3 py-2 text-sm text-white transition hover:opacity-80 disabled:opacity-60"
        >
          {enCours ? "Rejet..." : "Confirmer le rejet"}
        </button>
      </form>
    </details>
  );
}
