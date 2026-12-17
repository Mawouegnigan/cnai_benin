import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import BoutonPayer from "./BoutonPayer";
import BoutonSimuler from "./simuler/BoutonSimuler";

export const dynamic = "force-dynamic";
export const metadata = { title: "Paiement - CNAI-Bénin" };

const ligne = "my-2.5 text-[1.1rem]";

function formaterMontant(montant: number): string {
  return String(montant).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
}

export default async function PagePaiement() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const [profilRes, parametresRes, paiementsRes] = await Promise.all([
    supabase.from("profils").select("nom, prenom, statut").eq("id", user.id).maybeSingle(),
    supabase
      .from("parametres")
      .select("cle, valeur")
      .in("cle", ["montant_inscription_fcfa", "cotisation_mensuelle_fcfa", "paiement_mode_simulation"]),
    supabase
      .from("paiements")
      .select("statut")
      .eq("profil_id", user.id)
      .eq("type", "inscription")
      .order("created_at", { ascending: false })
      .limit(20),
  ]);

  const profil = profilRes.data;
  const valeurDe = (cle: string) =>
    parametresRes.data?.find((p) => p.cle === cle)?.valeur;
  const adhesionBrut = valeurDe("montant_inscription_fcfa");
  const cotisationBrut = valeurDe("cotisation_mensuelle_fcfa");
  const modeBrut = valeurDe("paiement_mode_simulation");
  const montant =
    typeof adhesionBrut === "number" && Number.isInteger(adhesionBrut) && adhesionBrut > 0 &&
    typeof cotisationBrut === "number" && Number.isInteger(cotisationBrut) && cotisationBrut > 0
      ? adhesionBrut + cotisationBrut
      : null;
  const simulation = typeof modeBrut === "boolean" ? modeBrut : null;
  const montantTexte = montant === null ? "" : formaterMontant(montant);

  const lecturePossible =
    !profilRes.error &&
    !parametresRes.error &&
    !paiementsRes.error &&
    montant !== null &&
    simulation !== null;
  const statuts = (paiementsRes.data ?? []).map((p) => p.statut);
  const confirme = statuts.includes("confirme");
  const enAttente = statuts.includes("en_attente");
  const dernier = statuts[0];
  const profilBloque =
    profil?.statut === "rejete" || profil?.statut === "suspendu";

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      {simulation && (
        <div className="bg-accent px-4 py-2 text-center font-bold text-white">
          MODE TEST ACTIF (simulation paiement)
        </div>
      )}
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Paiement d&apos;adhésion</h2>
        {!lecturePossible ? (
          <p className={`${ligne} font-bold text-[red]`}>
            Impossible d&apos;afficher la page de paiement pour le moment. Veuillez réessayer plus tard.
          </p>
        ) : !profil ? (
          <p className={`${ligne} font-bold text-[red]`}>Utilisateur introuvable.</p>
        ) : (
          <>
            <p className={ligne}>
              <strong>Membre :</strong> {profil.nom} {profil.prenom}
            </p>
            <p className={ligne}>
                            <strong>Montant :</strong> {montantTexte} FCFA (adhésion + cotisation du premier mois)
            </p>
            {simulation && (
              <p className={ligne}>Paiement simulé : aucun argent n&apos;est prélevé.</p>
            )}
            {confirme ? (
              <p className={ligne}>Votre inscription est déjà confirmée.</p>
            ) : profilBloque ? (
              <p className={`${ligne} font-bold text-[red]`}>
                Votre profil ne permet pas d&apos;effectuer ce paiement.
              </p>
            ) : (
              <>
                {enAttente ? (
                  <p className={ligne}>
                    Un paiement est en cours pour votre inscription. S&apos;il n&apos;aboutit pas, vous pouvez le relancer.
                  </p>
                ) : dernier === "echoue" || dernier === "annule" ? (
                  <p className={ligne}>
                    Votre précédent paiement n&apos;a pas abouti. Vous pouvez recommencer.
                  </p>
                ) : null}
                <BoutonPayer
                  libelle={enAttente ? "Relancer le paiement" : `Payer ${montantTexte} FCFA`}
                />
                {enAttente && simulation && <BoutonSimuler />}
              </>
            )}
          </>
        )}
        <div className="mt-5 text-center">
          <Link
            href="/attente"
            className="inline-block rounded-md bg-success px-[25px] py-3 text-white"
          >
            Statut de ma carte
          </Link>
        </div>
      </main>
      <Footer />
    </div>
  );
}