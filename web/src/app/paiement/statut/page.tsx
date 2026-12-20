import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";
export const metadata = { title: "Statut du paiement - CNAI-Bénin" };

const ISSUES = {
  confirme: {
    icone: "✔",
    titre: "Paiement confirmé",
    classe: "text-success",
    message: "Votre paiement est enregistré. Votre adhésion est en attente de validation par l'administrateur.",
  },
  en_attente: {
    icone: "…",
    titre: "Paiement en cours",
    classe: "text-accent",
    message: "Votre paiement n'est pas encore confirmé. Vous pouvez revenir à la page de paiement.",
  },
  echoue: {
    icone: "✖",
    titre: "Paiement échoué",
    classe: "text-[red]",
    message: "Le paiement n'a pas abouti. Vous pouvez réessayer.",
  },
  annule: {
    icone: "✖",
    titre: "Paiement annulé",
    classe: "text-[red]",
    message: "Ce paiement a été annulé. Vous pouvez recommencer.",
  },
} as const;

export default async function PageStatutPaiement() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const [profilRes, paiementRes] = await Promise.all([
    supabase.from("profils").select("nom, prenom").eq("id", user.id).maybeSingle(),
    supabase
      .from("paiements")
      .select("id, statut, montant_fcfa, confirme_le")
      .eq("profil_id", user.id)
      .eq("type", "inscription")
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle(),
  ]);

  const profil = profilRes.data;
  const paiement = paiementRes.data;
  const lecturePossible = !profilRes.error && !paiementRes.error;
  // Quittance du paiement confirme (lecture sous RLS : le membre ne voit que les siennes).
  let quittanceId: string | null = null;
  if (lecturePossible && paiement?.statut === "confirme") {
    const { data: quittance } = await supabase
      .from("quittances")
      .select("id")
      .eq("paiement_id", paiement.id)
      .limit(1)
      .maybeSingle();
    quittanceId = quittance?.id ?? null;
  }
  const issue = paiement ? ISSUES[paiement.statut] : null;
  const montantTexte = paiement
    ? String(paiement.montant_fcfa).replace(/\B(?=(\d{3})+(?!\d))/g, " ")
    : "";
  const dateConfirmation =
    paiement?.confirme_le
      ? new Date(paiement.confirme_le).toLocaleDateString("fr-FR", { timeZone: "Africa/Porto-Novo" })
      : null;

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6">
        {!lecturePossible ? (
          <p className="my-2.5 text-[1.1rem] font-bold text-[red]">
            Impossible d&apos;afficher le statut du paiement pour le moment. Veuillez réessayer plus tard.
          </p>
        ) : !paiement || !issue ? (
          <div className="text-center">
            <h2 className="text-2xl font-bold">Aucun paiement</h2>
            <p className="my-2.5 text-[1.1rem]">Vous n&apos;avez pas encore effectué de paiement d&apos;adhésion.</p>
            <Link href="/paiement" className="inline-block rounded-md bg-success px-[25px] py-3 text-white">
              Aller au paiement
            </Link>
          </div>
        ) : (
          <div className="rounded-[14px] bg-white p-10 text-center shadow-[0_15px_40px_rgba(0,0,0,0.1)]">
            <div className={`mb-4 text-[60px] font-bold ${issue.classe}`}>{issue.icone}</div>
            <h2 className={`text-2xl font-bold ${issue.classe}`}>{issue.titre}</h2>
            <hr className="my-4" />
            {profil && (
              <p className="my-2.5 text-[1.1rem]">
                <strong>{profil.nom} {profil.prenom}</strong>
              </p>
            )}
            <p className="my-2.5 text-[1.1rem]">Montant : {montantTexte} FCFA</p>
            {dateConfirmation && <p className="my-2.5 text-[1.1rem]">Confirmé le {dateConfirmation}</p>}
            <p className="my-2.5 text-[1.1rem]">{issue.message}</p>
                  {quittanceId && (
                    <p className="my-2.5 text-[1.1rem]">
                      {/* Lien simple, pas de Link : pas de prefetch, le PDF se genere au clic. */}
                      <a
                        href={`/espace/quittance?id=${quittanceId}`}
                        className="font-bold text-primary underline"
                      >
                        Télécharger ma quittance (PDF)
                      </a>
                    </p>
                  )}
            <Link
              href={paiement.statut === "confirme" ? "/attente" : "/paiement"}
              className="mt-4 inline-block rounded-md bg-success px-[25px] py-3 text-white"
            >
              {paiement.statut === "confirme" ? "Statut de ma carte" : "Retour au paiement"}
            </Link>
          </div>
        )}
      </main>
      <Footer />
    </div>
  );
}