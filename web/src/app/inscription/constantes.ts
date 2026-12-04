export const PROFESSIONS = ["AME Primaire", "AME Secondaire"] as const;

export type EtatInscription = {
  erreur: string | null;
  valeurs: Record<string, string>;
};

export const ETAT_INITIAL: EtatInscription = { erreur: null, valeurs: {} };