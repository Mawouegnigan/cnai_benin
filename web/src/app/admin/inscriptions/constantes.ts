// Etat renvoye par les actions Valider et Rejeter (useActionState).
// Ce fichier est separe de actions.ts : un fichier "use server" ne peut
// exporter que des fonctions asynchrones.
export type EtatDecision = {
  erreur: string | null;
};

export const ETAT_INITIAL: EtatDecision = { erreur: null };
