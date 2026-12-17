import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";
export const metadata = { title: "Ma cotisation - CNAI-Bénin" };

const ligne = "my-2.5 text-[1.1rem]";
const titre = "mt-6 text-xl font-semibold text-primary";
const FUSEAU = "Africa/Porto-Novo";

const SITUATIONS = {
  sans_cotisation: { libelle: "Aucune cotisation enregistrée", classe: "text-gray-600" },
  a_jour: { libelle: "À jour", classe: "text-success" },
  a_regulariser: { libelle: "À régulariser", classe: "text-accent" },
  en_retard: { libelle: "En retard", classe: "text-[red]" },
  en_retard_prolonge: { libelle: "En retard prolongé", classe: "text-[red]" },
} as const;

function formaterMontant(montant: number): string {
  return String(montant).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
}

function formaterDate(date: string): string {
  return new Date(date).toLocaleDateString("fr-FR", { timeZone: FUSEAU });
}

function formaterMois(date: string): string {
  return new Date(date).toLocaleDateString("fr-FR", {
    timeZone: FUSEAU,
    month: "long",
    year: "numeric",
  });
}

export default async function PageCotisation() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const { data: profil, error: erreurProfil } = await supabase
    .from("profils")
    .select("statut")
    .eq("id", user.id)
    .maybeSingle();

  // Un membre suspendu garde l'acces : il doit pouvoir regler ses arrieres.
  if (profil && profil.statut !== "valide" && profil.statut !== "suspendu") {
    redirect("/attente");
  }

  const [situationRes, parametreRes, paiementsRes, adhesionRes] = await Promise.all([
    supabase.rpc("ma_situation_cotisation"),
    supabase
      .from("parametres")
      .select("valeur")
      .eq("cle", "cotisation_mensuelle_fcfa")
      .maybeSingle(),
    supabase
      .from("paiements")
      .select("id, type, nb_mois, montant_fcfa, confirme_le")
      .eq("profil_id", user.id)
      .eq("statut", "confirme")
      .in("type", ["inscription", "cotisation"])
      .order("confirme_le", { ascending: false }),
    supabase
      .from("adhesions")
      .select("date_fin")
      .eq("profil_id", user.id)
      .order("date_fin", { ascending: false })
      .limit(1)
      .maybeSingle(),
  ]);

  const situation = situationRes.data?.[0];
  const mensualite = parametreRes.data?.valeur;
  const lecturePossible =
    !erreurProfil &&
    !!profil &&
    !situationRes.error &&
    !!situation &&
    !paiementsRes.error &&
    !adhesionRes.error &&
    typeof mensualite === "number";

  const impayes = situation?.mois_impayes ?? 0;
  const paiements = paiementsRes.data ?? [];

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Ma cotisation</h2>
        {!lecturePossible ? (
          <p className={`${ligne} font-bold text-[red]`}>
            Impossible d&apos;afficher votre cotisation pour le moment. Veuillez réessayer plus tard.
          </p>
        ) : (
          <>
            <section className="mt-5 rounded-[10px] border border-[#ccc] bg-white p-5">
              <p className={`text-2xl font-bold ${SITUATIONS[situation.situation].classe}`}>
                {SITUATIONS[situation.situation].libelle}
              </p>
              <p className={ligne}>Cotisation mensuelle : {formaterMontant(mensualite)} FCFA</p>
              {situation.dernier_mois_couvert && (
                <p className={ligne}>
                  Couvert jusqu&apos;à : {formaterMois(situation.dernier_mois_couvert)}
                </p>
              )}
              {impayes > 0 && (
                <p className={`${ligne} font-bold`}>
                  {impayes} mois impayé{impayes > 1 ? "s" : ""} · {formaterMontant(impayes * mensualite)}{" "}
                  FCFA à régler
                </p>
              )}
              {profil.statut === "suspendu" && (
                <p className={`${ligne} font-bold text-[red]`}>Votre adhésion est suspendue.</p>
              )}
              <p className="mt-3 text-sm text-gray-600">
                Le paiement de la cotisation en ligne sera disponible prochainement.
              </p>
            </section>

            <h3 className={titre}>Mes paiements</h3>
            {paiements.length === 0 ? (
              <p className={ligne}>Aucun paiement confirmé.</p>
            ) : (
              <div className="mt-3 overflow-x-auto">
                <table className="w-full text-left">
                  <thead>
                    <tr className="border-b border-[#ccc]">
                      <th className="py-2 pr-3">Date</th>
                      <th className="py-2 pr-3">Nature</th>
                      <th className="py-2 pr-3">Mois</th>
                      <th className="py-2 text-right">Montant</th>
                    </tr>
                  </thead>
                  <tbody>
                    {paiements.map((p) => (
                      <tr key={p.id} className="border-b border-[#eee]">
                        <td className="py-2 pr-3">{p.confirme_le ? formaterDate(p.confirme_le) : "-"}</td>
                        <td className="py-2 pr-3">
                          {p.type === "inscription" ? "Inscription" : "Cotisation"}
                        </td>
                        <td className="py-2 pr-3">{p.nb_mois ?? 1}</td>
                        <td className="py-2 text-right">{formaterMontant(p.montant_fcfa)} FCFA</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}

            <h3 className={titre}>Ma carte</h3>
            <p className={ligne}>
              {adhesionRes.data
                ? `Échéance : ${formaterDate(adhesionRes.data.date_fin)}`
                : "Aucune carte enregistrée."}
            </p>
          </>
        )}
        <div className="mt-5 text-center">
          <Link
            href={profil?.statut === "suspendu" ? "/attente" : "/espace"}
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
