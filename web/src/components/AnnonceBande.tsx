import { Fragment } from "react";

export type AnnonceAffichee = {
  id: string;
  texte: string;
  lien: string | null;
};

function Contenu({
  annonces,
  avecLiens,
}: {
  annonces: AnnonceAffichee[];
  avecLiens: boolean;
}) {
  return (
    <>
      {"📢 "}
      {annonces.map((a) => (
        <Fragment key={a.id}>
          {avecLiens && a.lien ? (
            <a href={a.lien} className="underline">
              {a.texte}
            </a>
          ) : (
            a.texte
          )}
          {" 📢 "}
        </Fragment>
      ))}
    </>
  );
}

export default function AnnonceBande({
  annonces,
}: {
  annonces: AnnonceAffichee[];
}) {
  if (annonces.length === 0) return null;
  return (
    <div className="my-[15px] overflow-hidden bg-primary p-2.5 text-white" role="note">
      <div className="annonce-defile whitespace-nowrap">
        <span className="px-8">
          <Contenu annonces={annonces} avecLiens />
        </span>
        <span className="px-8" aria-hidden="true">
          <Contenu annonces={annonces} avecLiens={false} />
        </span>
        <span className="px-8" aria-hidden="true">
          <Contenu annonces={annonces} avecLiens={false} />
        </span>
        <span className="px-8" aria-hidden="true">
          <Contenu annonces={annonces} avecLiens={false} />
        </span>
      </div>
    </div>
  );
}