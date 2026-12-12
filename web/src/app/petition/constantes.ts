// Etat renvoye par l'action Signer (useActionState).
// Ce fichier est separe de actions.ts : un fichier "use server" ne peut
// exporter que des fonctions asynchrones.
export type EtatSignature = {
  erreur: string | null;
};

export const ETAT_INITIAL: EtatSignature = { erreur: null };
