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

  return (
    <form
      action={action}
      onSubmit={(e) => {
        const question = suspension
          ? `Suspendre l'adhésion de ${nomComplet} ?`
          : `Réactiver l'adhésion de ${nomComplet} ?`;
        if (!window.confirm(question)) {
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
        className={`cursor-pointer rounded-[5px] px-3 py-2 text-sm text-white transition hover:opacity-80 disabled:opacity-60 ${
          suspension ? "bg-[#FF8C00]" : "bg-success"
        }`}
      >
        {suspension
          ? enCours
            ? "Suspension..."
            : "Suspendre"
          : enCours
            ? "Réactivation..."
            : "Réactiver"}
      </button>
    </form>
  );
}
