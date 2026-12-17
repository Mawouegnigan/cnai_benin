// Etat renvoye par les actions Suspendre et Reactiver (useActionState).
// Ce fichier n'est pas "use server" : un fichier "use server" ne peut
// exporter que des fonctions asynchrones.
export type EtatStatut = {
  erreur: string | null;
};

export const ETAT_INITIAL: EtatStatut = { erreur: null };
