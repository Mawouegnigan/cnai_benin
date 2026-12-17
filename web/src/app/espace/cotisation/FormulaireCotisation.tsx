"use client";

import { useActionState } from "react";
import { payerCotisation, simulerCotisation, type EtatCotisation } from "./actions";

type Props = {
  mensualite: number;
  enAttente: { nbMois: number; montant: number; simulation: boolean } | null;
};

const ETAT_INITIAL: EtatCotisation = { erreur: null };
const bouton = "rounded-md bg-success px-[25px] py-3 text-white disabled:opacity-60";

function formaterMontant(montant: number): string {
  return String(montant).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
}

export default function FormulaireCotisation({ mensualite, enAttente }: Props) {
  const [etatPaiement, payer, paiementEnCours] = useActionState(payerCotisation, ETAT_INITIAL);
  const [etatSimulation, simuler, simulationEnCours] = useActionState(
    simulerCotisation,
    ETAT_INITIAL,
  );
  const occupe = paiementEnCours || simulationEnCours;
  const erreur = etatPaiement.erreur ?? etatSimulation.erreur;

  return (
    <div className="mt-4 border-t border-[#eee] pt-4">
      <form action={payer} className="flex flex-wrap items-end gap-3">
        <label className="flex flex-col">
          <span className="mb-1 font-semibold">Nombre de mois à payer</span>
          <select key={enAttente?.nbMois ?? 1} name="nbMois" defaultValue={enAttente?.nbMois ?? 1} className="rounded-md border border-[#ccc] bg-white px-3 py-3">
            {Array.from({ length: 12 }, (_, i) => i + 1).map((n) => (
              <option key={n} value={n}>
                {n} mois : {formaterMontant(n * mensualite)} FCFA
              </option>
            ))}
          </select>
        </label>
        <button type="submit" disabled={occupe} className={bouton}>
          {paiementEnCours ? "Préparation…" : "Payer ma cotisation"}
        </button>
      </form>

      {enAttente && (
        <div className="mt-4 rounded-md border border-[#ccc] p-4">
          <p className="font-semibold">
            Paiement en attente : {enAttente.nbMois} mois, {formaterMontant(enAttente.montant)} FCFA
          </p>
          {enAttente.simulation ? (
            <form action={simuler} className="mt-3">
              <p className="mb-2 text-sm text-gray-600">
                Mode test : aucune somme réelle n&apos;est débitée.
              </p>
              <button type="submit" disabled={occupe} className={bouton}>
                {simulationEnCours ? "Confirmation…" : "Simuler le paiement"}
              </button>
            </form>
          ) : (
            <p className="mt-2 text-sm text-gray-600">En attente de confirmation.</p>
          )}
        </div>
      )}

      {erreur && (
        <p role="alert" className="mt-3 font-bold text-[red]">
          {erreur}
        </p>
      )}
    </div>
  );
}
