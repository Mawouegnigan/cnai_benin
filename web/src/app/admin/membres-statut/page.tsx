import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import BoutonChangerStatut from "./BoutonChangerStatut";

export const dynamic = "force-dynamic";
export const metadata = { title: "Statut des membres - CNAI-Bénin" };

const LIMITE = 50;
const ligne = "my-2.5 text-[1.1rem]";
const th = "border-b-2 border-primary px-2 py-2";
const td = "border-b border-gray-300 px-2 py-2 align-top";

// Liste blanche : seules ces deux valeurs peuvent etre affichees.
const BANDEAUX = {
  suspendu: "L'adhésion du membre a été suspendue.",
  reactive: "L'adhésion du membre a été réactivée.",
} as const;

const SITUATIONS: Record<string, string> = {
  sans_cotisation: "Sans cotisation enregistrée",
  a_jour: "À jour",
  a_regulariser: "À régulariser",
  en_retard: "En retard",
  en_retard_prolonge: "En retard prolongé",
};

type Parametre = string | string[] | undefined;

function premier(valeur: Parametre): string | undefined {
  return Array.isArray(valeur) ? valeur[0] : valeur;
}

// La recherche est injectee dans un filtre PostgREST : on ne garde que lettres,
// chiffres, espaces et tirets (aucune virgule, parenthese, point ni joker).
function nettoyerRecherche(brut: string | undefined): string {
  if (!brut) return "";
  return brut.replace(/[^\p{L}\p{N} -]/gu, "").trim().slice(0, 40);
}

export default async function PageStatutMembres({
  searchParams,
}: {
  searchParams: Promise<{
    resultat?: Parametre;
    statut?: Parametre;
    q?: Parametre;
  }>;
}) {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const params = await searchParams;
  const resultat = premier(params.resultat);
  const bandeau =
    resultat === "suspendu" || resultat === "reactive"
      ? BANDEAUX[resultat]
      : null;
  const statutBrut = premier(params.statut);
  const filtre =
    statutBrut === "valide" || statutBrut === "suspendu" ? statutBrut : null;
  const recherche = nettoyerRecherche(premier(params.q));

  const { data: moi, error: erreurMoi } = await supabase
    .from("profils")
    .select("role")
    .eq("id", user.id)
    .maybeSingle();
  const estNational = moi?.role === "admin_national";
  const estAdminDepartement = moi?.role === "admin_departement";

  // Seul l'admin national agit ici : la page ne charge rien pour les autres.
  // La base applique de toute facon ses gardes (42501, 23514).
  let requete = supabase
    .from("profils")
    .select("id, nom, prenom, matricule, departement_id, statut, motif_suspension")
    .neq("id", user.id);
  requete = filtre
    ? requete.eq("statut", filtre)
    : requete.in("statut", ["valide", "suspendu"]);
  if (recherche) {
    requete = requete.or(
      `nom.ilike.%${recherche}%,prenom.ilike.%${recherche}%,matricule.ilike.%${recherche}%`,
    );
  }

  const [listeRes, departementsRes, situationsRes] = estNational
    ? await Promise.all([
        requete.order("nom").order("prenom").limit(LIMITE + 1),
        supabase.from("departements").select("id, nom"),
        supabase.rpc("situations_cotisation_admin"),
      ])
    : [null, null, null];

  const lecturePossible =
    !erreurMoi &&
    moi !== null &&
    (!estNational ||
      (listeRes !== null &&
        departementsRes !== null &&
        !listeRes.error &&
        !departementsRes.error));

  const membres = (listeRes?.data ?? []).slice(0, LIMITE);
  const tropLong = (listeRes?.data?.length ?? 0) > LIMITE;
  const departements = new Map(
    (departementsRes?.data ?? []).map((d) => [d.id, d.nom] as const),
  );
  // Une erreur sur les situations n'empeche pas d'agir : colonne "Indisponible".
  const situations = situationsRes?.error
    ? null
    : new Map(
        (situationsRes?.data ?? []).map((s) => [s.profil_id, s] as const),
      );

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[900px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Statut des membres</h2>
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
        ) : (
          <>
            <form method="get" className="my-3 flex flex-wrap items-end gap-3">
              <div className="grid gap-1">
                <label htmlFor="q" className="text-sm">
                  Nom, prénom ou matricule
                </label>
                <input
                  id="q"
                  name="q"
                  type="search"
                  maxLength={40}
                  defaultValue={recherche}
                  className="rounded-[5px] border border-gray-400 p-2 text-sm"
                />
              </div>
              <div className="grid gap-1">
                <label htmlFor="statut" className="text-sm">
                  Statut
                </label>
                <select
                  id="statut"
                  name="statut"
                  defaultValue={filtre ?? ""}
                  className="rounded-[5px] border border-gray-400 p-2 text-sm"
                >
                  <option value="">Tous</option>
                  <option value="valide">Validés</option>
                  <option value="suspendu">Suspendus</option>
                </select>
              </div>
              <button
                type="submit"
                className="cursor-pointer rounded-[5px] bg-success px-4 py-2 text-sm text-white transition hover:opacity-80"
              >
                Filtrer
              </button>
            </form>
            {membres.length === 0 ? (
              <p className={`${ligne} text-center font-bold`}>Aucun membre trouvé.</p>
            ) : (
              <>
                {tropLong && (
                  <p className={ligne}>
                    Seuls les {LIMITE} premiers membres sont affichés : affinez la recherche.
                  </p>
                )}
                <div className="overflow-x-auto">
                  <table className="w-full border-collapse text-left text-sm">
                    <thead>
                      <tr>
                        <th className={th}>Matricule</th>
                        <th className={th}>Nom</th>
                        <th className={th}>Prénom</th>
                        <th className={th}>Département</th>
                        <th className={th}>Statut</th>
                        <th className={th}>Cotisations</th>
                        <th className={th}>Action</th>
                      </tr>
                    </thead>
                    <tbody>
                      {membres.map((m) => {
                        const nomComplet = `${m.prenom} ${m.nom}`;
                        const suspendu = m.statut === "suspendu";
                        const situation = situations?.get(m.id);
                        return (
                          <tr key={m.id}>
                            <td className={td}>{m.matricule ?? "-"}</td>
                            <td className={td}>{m.nom}</td>
                            <td className={td}>{m.prenom}</td>
                            <td className={td}>
                              {departements.get(m.departement_id) ?? "-"}
                            </td>
                            <td className={td}>
                              {suspendu ? (
                                <>
                                  <span className="font-bold text-[#FF8C00]">Suspendu</span>
                                  <span className="mt-1 block text-xs text-gray-600">
                                    {m.motif_suspension
                                      ? `Motif : ${m.motif_suspension}`
                                      : "Aucun motif enregistré"}
                                  </span>
                                </>
                              ) : (
                                <span className="font-bold text-success">Validé</span>
                              )}
                            </td>
                            <td className={td}>
                              {situations === null || !situation ? (
                                <span className="font-bold text-gray-500">Indisponible</span>
                              ) : (
                                <>
                                  {SITUATIONS[situation.situation] ?? "-"}
                                  {situation.mois_impayes
                                    ? ` (${situation.mois_impayes} mois)`
                                    : ""}
                                </>
                              )}
                            </td>
                            <td className={td}>
                              <div className="min-w-[140px]">
                                <BoutonChangerStatut
                                  mode={suspendu ? "reactiver" : "suspendre"}
                                  profilId={m.id}
                                  nomComplet={nomComplet}
                                />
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
          </>
        )}
        <div className="mt-5 text-center">
          <Link
            href="/"
            className="inline-block rounded-md bg-success px-[25px] py-3 text-white"
          >
            ← Retour
          </Link>
        </div>
      </main>
      <Footer />
    </div>
  );
}
