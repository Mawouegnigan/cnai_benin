export type EtatPaiement = {
  erreur: string | null;
};

export const ETAT_INITIAL: EtatPaiement = { erreur: null };