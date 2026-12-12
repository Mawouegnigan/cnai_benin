import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import BoutonValider from "./BoutonValider";
import FormulaireRejet from "./FormulaireRejet";

export const dynamic = "force-dynamic";
export const metadata = { title: "Inscriptions en attente - CNAI-Bénin" };

const LIMITE = 50;
const ligne = "my-2.5 text-[1.1rem]";
const th = "border-b-2 border-primary px-2 py-2";
const td = "border-b border-gray-300 px-2 py-2 align-top";

// Liste blanche : seule une de ces deux valeurs peut etre affichee.
const BANDEAUX = {
  valide: "L'inscription a été validée.",
  rejete: "L'inscription a été rejetée.",
} as const;

function formaterDate(iso: string): string {
  return new Date(iso).toLocaleDateString("fr-FR", {
    timeZone: "Africa/Porto-Novo",
  });
}

export default async function PageInscriptions({
  searchParams,
}: {
  searchParams: Promise<{ resultat?: string | string[] }>;
}) {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const { resultat } = await searchParams;
  const bandeau =
    resultat === "valide" || resultat === "rejete" ? BANDEAUX[resultat] : null;

  const { data: moi, error: erreurMoi } = await supabase
    .from("profils")
    .select("role")
    .eq("id", user.id)
    .maybeSingle();
  const estNational = moi?.role === "admin_national";
  const estAdminDepartement = moi?.role === "admin_departement";

  // Seul l'admin national decide : la page ne charge rien pour les autres.
  // La base refuse de toute facon la decision a un autre role (erreur 42501).
  const [listeRes, departementsRes] = estNational
    ? await Promise.all([
        supabase
          .from("profils")
          .select("id, nom, prenom, email, telephone, departement_id, created_at")
          .eq("statut", "en_attente")
          .neq("id", user.id)
          .order("created_at", { ascending: false })
          .limit(LIMITE + 1),
        supabase.from("departements").select("id, nom"),
      ])
    : [null, null];

  const lecturePossible =
    !erreurMoi &&
    moi !== null &&
    (!estNational ||
      (listeRes !== null &&
        departementsRes !== null &&
        !listeRes.error &&
        !departementsRes.error));

  const inscrits = (listeRes?.data ?? []).slice(0, LIMITE);
  const tropLong = (listeRes?.data?.length ?? 0) > LIMITE;
  const departements = new Map(
    (departementsRes?.data ?? []).map((d) => [d.id, d.nom] as const),
  );

  // La fonction SQL repond oui ou non apres avoir verifie les droits :
  // l'admin de departement ne voit ni montant ni reference.
  const confirmations = await Promise.all(
    inscrits.map(async (i) => {
      const { data, error } = await supabase.rpc("paiement_inscription_confirme", {
        p_profil: i.id,
      });
      return error ? null : data === true;
    }),
  );

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[900px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Inscriptions en attente</h2>
        {bandeau && (
          <p className={`${ligne} font-bold text-success`} role="status">
            {bandeau}
          </p>
        )}
        {!lecturePossible ? (
          <p className={`${ligne} font-bold text-[red]`}>
            Impossible d&apos;afficher la page pour le moment. Veuillez réessayer plus tard.
          </p>
        ) : !estNational ? (
          <p className={`${ligne} font-bold text-[red]`}>
            {estAdminDepartement
              ? "Accès réservé à l'administrateur national."
              : "Accès réservé aux administrateurs."}
          </p>
        ) : inscrits.length === 0 ? (
          <p className={`${ligne} text-center font-bold`}>Aucun membre en attente.</p>
        ) : (
          <>
            {tropLong && (
              <p className={ligne}>
                Seules les {LIMITE} inscriptions les plus récentes sont affichées.
              </p>
            )}
            <div className="overflow-x-auto">
              <table className="w-full border-collapse text-left text-sm">
                <thead>
                  <tr>
                    <th className={th}>Nom</th>
                    <th className={th}>Prénom</th>
                    <th className={th}>Email</th>
                    <th className={th}>Téléphone</th>
                    <th className={th}>Département</th>
                    <th className={th}>Inscrit le</th>
                    <th className={th}>Paiement</th>
                    <th className={th}>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {inscrits.map((i, index) => {
                    const confirme = confirmations[index];
                    const nomComplet = `${i.prenom} ${i.nom}`;
                    return (
                      <tr key={i.id}>
                        <td className={td}>{i.nom}</td>
                        <td className={td}>{i.prenom}</td>
                        <td className={td}>{i.email}</td>
                        <td className={td}>{i.telephone}</td>
                        <td className={td}>{departements.get(i.departement_id) ?? "-"}</td>
                        <td className={td}>{formaterDate(i.created_at)}</td>
                        <td className={td}>
                          {confirme === true ? (
                            <span className="font-bold text-success">Confirmé</span>
                          ) : confirme === false ? (
                            <span className="font-bold text-gray-500">Non confirmé</span>
                          ) : (
                            <span className="font-bold text-[red]">Indisponible</span>
                          )}
                        </td>
                        <td className={td}>
                          <div className="grid min-w-[180px] gap-3">
                            {confirme === true && (
                              <BoutonValider profilId={i.id} nomComplet={nomComplet} />
                            )}
                            <FormulaireRejet profilId={i.id} nomComplet={nomComplet} />
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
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
