import type { TexteOfficiel } from "@/contenu/textes/types";

export default function ContenuTexte({ texte }: { texte: TexteOfficiel }) {
  return (
    <div className="text-gray-700">
      {texte.sections.map((section) => (
        <section key={section.titre} className="mt-8 first:mt-0">
          <h3 className="text-lg font-semibold text-primary">
            {section.titre}
          </h3>
          {section.articles.map((article) => (
            <div key={article.intitule} className="mt-4">
              <p>
                <strong>{article.intitule}</strong> {article.paragraphes[0]}
              </p>
              {article.paragraphes.slice(1).map((paragraphe, i) => (
                <p key={i} className="mt-1">
                  {paragraphe}
                </p>
              ))}
            </div>
          ))}
        </section>
      ))}
      <div className="mt-8 text-right italic">
        {texte.cloture.map((ligne) => (
          <p key={ligne}>{ligne}</p>
        ))}
      </div>
    </div>
  );
}
