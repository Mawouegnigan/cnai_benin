export type EtatConnexion = {
  erreur: string | null;
  email: string;
};

export const ETAT_INITIAL: EtatConnexion = { erreur: null, email: "" };