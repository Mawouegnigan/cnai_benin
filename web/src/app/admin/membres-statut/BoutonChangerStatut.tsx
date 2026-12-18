"use client";

import { useActionState } from "react";
import { reactiverMembre, suspendreMembre } from "./actions";
import { ETAT_INITIAL } from "./constantes";

export default function BoutonChangerStatut({
  mode,
  profilId,
  nomComplet,
}: {
  mode: "suspendre" | "reactiver";
  profilId: string;
  nomComplet: string;
}) {
  const suspension = mode === "suspendre";
  const [etat, action, enCours] = useActionState(
    suspension ? suspendreMembre : reactiverMembre,
    ETAT_INITIAL,
  );

  const erreur = etat.erreur && (
    <p className="font-bold text-[red]" role="alert">
      {etat.erreur}
    </p>
  );

  if (suspension) {
    return (
      <details open={etat.erreur !== null}>
        <summary className="cursor-pointer text-sm font-bold">Suspendre</summary>
        <form
          action={action}
          onSubmit={(e) => {
            if (!window.confirm(`Suspendre l'adhésion de ${nomComplet} ?`)) {
              e.preventDefault();
            }
          }}
          className="mt-2 grid gap-2"
        >
          <input type="hidden" name="profil_id" value={profilId} />
          <label className="text-sm" htmlFor={`motif-${profilId}`}>
            Motif de la suspension (obligatoire)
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
          {erreur}
          <button
            type="submit"
            disabled={enCours}
            className="cursor-pointer rounded-[5px] bg-[#FF8C00] px-3 py-2 text-sm text-white transition hover:opacity-80 disabled:opacity-60"
          >
            {enCours ? "Suspension..." : "Confirmer la suspension"}
          </button>
        </form>
      </details>
    );
  }

  return (
    <form
      action={action}
      onSubmit={(e) => {
        if (!window.confirm(`Réactiver l'adhésion de ${nomComplet} ?`)) {
          e.preventDefault();
        }
      }}
      className="grid gap-1"
    >
      <input type="hidden" name="profil_id" value={profilId} />
      {erreur}
      <button
        type="submit"
        disabled={enCours}
        className="cursor-pointer rounded-[5px] bg-success px-3 py-2 text-sm text-white transition hover:opacity-80 disabled:opacity-60"
      >
        {enCours ? "Réactivation..." : "Réactiver"}
      </button>
    </form>
  );
}
