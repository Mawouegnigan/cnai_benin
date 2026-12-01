import Link from "next/link";

export type Actualite = {
  id: string;
  titre: string;
  date_publication: string;
  media?: string | null;
};

export default function ActualitesRecentes({
  actus = [],
}: {
  actus?: Actualite[];
}) {
  return (
    <>
      <section
        id="actualites"
        className="mx-auto w-[90%] max-w-[1200px] py-5 lg:w-full lg:px-4"
      >
        <h2 className="text-2xl font-bold text-primary">Actualités récentes</h2>

        {actus.length === 0 ? (
          <p className="mt-2.5 text-[1.1rem]">Aucune actualité.</p>
        ) : (
          <div className="mt-5 grid grid-cols-[repeat(auto-fit,minmax(300px,1fr))] gap-5">
            {actus.map((a) => (
              <div
                key={a.id}
                className="flex flex-col items-center overflow-hidden rounded-[10px] border border-[#ccc] bg-white p-2.5 transition duration-300 hover:-translate-y-[5px] hover:shadow-[0_10px_20px_rgba(0,0,0,0.2)]"
              >
                {a.media && (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={a.media}
                    alt=""
                    className="mb-2.5 h-[200px] w-full rounded-[5px] object-cover"
                  />
                )}
                <h3 className="my-[5px] text-center text-[1.1rem] font-semibold text-primary">
                  {a.titre}
                </h3>
                <small className="mt-[5px] block text-center text-[#888]">
                  {new Date(a.date_publication).toLocaleDateString("fr-FR")}
                </small>
              </div>
            ))}
          </div>
        )}
      </section>

      {actus.length > 0 && (
        <div className="mt-5 text-center">
          <Link
            href="/actualites"
            className="inline-block rounded-lg bg-primary px-5 py-3 font-semibold text-white transition duration-300 hover:-translate-y-0.5 hover:bg-primary-dark"
          >
            Voir plus d&apos;actualités
          </Link>
        </div>
      )}
    </>
  );
}