import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";
export const metadata = { title: "Statut de ma carte - CNAI-Bénin" };

const STATUTS = {
  en_attente: { libelle: "En attente", classe: "text-accent" },
  valide: { libelle: "Validé", classe: "text-success" },
  rejete: { libelle: "Rejeté", classe: "text-[red]" },
  suspendu: { libelle: "Suspendu", classe: "text-[red]" },
} as const;

const ligne = "my-2.5 text-[1.1rem]";

export default async function PageAttente() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const { data: profil } = await supabase
    .from("profils")
    .select("nom, prenom, email, statut, motif_rejet")
    .eq("id", user.id)
    .maybeSingle();

  const { data: paiements } = await supabase.from("paiements").select("id").eq("profil_id", user.id).eq("type", "inscription").eq("statut", "confirme").limit(1); return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Statut de votre carte</h2>
        {!profil ? (
          <p className={`${ligne} font-bold text-[red]`}>Utilisateur introuvable.</p>
        ) : (
          <>
            <p className={ligne}>
              <strong>Nom :</strong> {profil.nom} {profil.prenom}
            </p>
            <p className={ligne}>
              <strong>Email :</strong> {profil.email}
            </p>
            <p className={ligne}>
              <strong>Statut :</strong>{" "}
              <span className={`font-bold ${STATUTS[profil.statut].classe}`}>
                {STATUTS[profil.statut].libelle}
              </span>
            </p>
            {profil.statut === "rejete" && profil.motif_rejet && (
              <p className={ligne}>
                <strong>Motif :</strong> {profil.motif_rejet}
              </p>
            )}
            {profil.statut === "en_attente" && paiements?.length === 0 && (<Link href="/paiement" className="my-4 block rounded-md bg-primary px-[25px] py-3 text-center text-white">Payer mon inscription</Link>)}{profil.statut === "valide" && (
              <p className={ligne}>
                Votre adhésion est validée.{" "}
                <Link href="/espace" className="font-semibold text-primary underline">
                  Accéder à mon espace
                </Link>
              </p>
            )}
            {profil.statut === "suspendu" && (
              <p className={ligne}>
                Votre adhésion est suspendue. Une fois vos cotisations régularisées, un
                administrateur pourra la réactiver.{" "}
                <Link href="/espace/cotisation" className="font-semibold text-primary underline">
                  Régler mes cotisations
                </Link>
              </p>
            )}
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
