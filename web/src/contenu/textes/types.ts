export type IdentifiantTexte = "statuts" | "reglement";

export type ArticleTexte = {
  /** Intitulé tel qu'imprimé, deux-points compris (« Article 1 : », « Article 7: », « Article 42 »). */
  intitule: string;
  /** Un élément par alinéa, puce ou numéro, dans l'ordre du document. */
  paragraphes: string[];
};

export type SectionTexte = {
  titre: string;
  articles: ArticleTexte[];
};

export type TexteOfficiel = {
  id: IdentifiantTexte;
  titre: string;
  organisation: string;
  /** Identifiant de version : date d'adoption par le Congrès (AAAA-MM-JJ). */
  version: string;
  adoptionLe: string;
  lieu: string;
  sections: SectionTexte[];
  /** Lignes de clôture du document, telles qu'imprimées. */
  cloture: string[];
};
