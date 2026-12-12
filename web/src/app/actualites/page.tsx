import Link from "next/link";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";
export const metadata = { title: "Actualités - CNAI-Bénin" };

const LIMITE = 30;
const ligne = "my-2.5 text-[1.1rem]";
const COLONNES =
  "id, titre, contenu, type_media, fichier_path, video_url, publiee_le";

type Fiche = {
  id: string;
  titre: string;
  contenu: string | null;
  type_media: string;
  fichier_path: string | null;
  video_url: string | null;
  publiee_le: string | null;
};

function formaterDate(iso: string): string {
  return new Date(iso).toLocaleDateString("fr-FR", {
    timeZone: "Africa/Porto-Novo",
  });
}

// Seule une adresse https est proposee comme lien vers une video.
function lienVideo(url: string | null): string | null {
  return url !== null && url.startsWith("https://") ? url : null;
}

function CarteActualite({
  fiche,
  urlBase,
}: {
  fiche: Fiche;
  urlBase: string | undefined;
}) {
  const image =
    fiche.type_media === "image" && fiche.fichier_path
      ? `${urlBase}/storage/v1/object/public/actualites/${fiche.fichier_path}`
      : null;
  const video = lienVideo(fiche.video_url);

  return (
    <article className="flex flex-col overflow-hidden rounded-[10px] border border-[#ccc] bg-white p-2.5">
      {image && (
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={image}
          alt=""
          className="mb-2.5 h-[200px] w-full rounded-[5px] object-cover"
        />
      )}
      <h3 className="my-[5px] text-[1.1rem] font-semibold text-primary">
        {fiche.titre}
      </h3>
      {fiche.publiee_le && (
        <small className="block text-[#888]">{formaterDate(fiche.publiee_le)}</small>
      )}
      {fiche.contenu && (
        <p className="mt-2.5 whitespace-pre-line">{fiche.contenu}</p>
      )}
      {video && (
        <a
          href={video}
          target="_blank"
          rel="noopener noreferrer"
          className="mt-2.5 font-semibold text-primary underline"
        >
          Voir la vidéo
        </a>
      )}
    </article>
  );
}

function Rubrique({
  id,
  titre,
  vide,
  fiches,
  urlBase,
}: {
  id: string;
  titre: string;
  vide: string;
  fiches: Fiche[];
  urlBase: string | undefined;
}) {
  return (
    <section id={id} className="mt-8 first:mt-0">
      <h2 className="text-2xl font-bold text-primary">{titre}</h2>
      {fiches.length === 0 ? (
        <p className={ligne}>{vide}</p>
      ) : (
        <div className="mt-5 grid grid-cols-[repeat(auto-fit,minmax(300px,1fr))] gap-5">
          {fiches.map((f) => (
            <CarteActualite key={f.id} fiche={f} urlBase={urlBase} />
          ))}
        </div>
      )}
    </section>
  );
}

export default async function PageActualites() {
  const supabase = await creerClientServeur();

  const lire = (rubrique: "actualite" | "realisation") =>
    supabase
      .from("actualites")
      .select(COLONNES)
      .eq("publiee", true)
      .eq("rubrique", rubrique)
      .order("publiee_le", { ascending: false })
      .limit(LIMITE);

  const [actusRes, realisationsRes] = await Promise.all([
    lire("actualite"),
    lire("realisation"),
  ]);

  const erreur = actusRes.error ?? realisationsRes.error;
  if (erreur) {
    console.error("Erreur inattendue (actualites) :", erreur.code ?? "inconnue");
  }
  const urlBase = process.env.NEXT_PUBLIC_SUPABASE_URL;

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[1200px] flex-1 py-6">
        {erreur ? (
          <p className={`${ligne} font-bold text-[red]`}>
            Impossible d&apos;afficher les actualités pour le moment. Veuillez réessayer plus tard.
          </p>
        ) : (
          <>
            <Rubrique
              id="actualites"
              titre="Actualités"
              vide="Aucune actualité pour le moment."
              fiches={actusRes.data ?? []}
              urlBase={urlBase}
            />
            <Rubrique
              id="realisations"
              titre="Réalisations"
              vide="Aucune réalisation pour le moment."
              fiches={realisationsRes.data ?? []}
              urlBase={urlBase}
            />
          </>
        )}
        <div className="mt-5 text-center">
          <Link
            href="/"
            className="inline-block rounded-md bg-success px-[25px] py-3 text-white"
          >
            ← Retour à l&apos;accueil
          </Link>
        </div>
      </main>
      <Footer />
    </div>
  );
}
