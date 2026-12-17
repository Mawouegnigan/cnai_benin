import type { ReactNode } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";
export const metadata = { title: "Mon espace - CNAI-Bénin" };

const ligne = "my-2.5 text-[1.1rem]";
const FUSEAU = "Africa/Porto-Novo";

const TYPES_ADHESION = {
  inscription: "Inscription",
  renouvellement: "Renouvellement",
} as const;

function formaterDate(date: string): string {
  return new Date(date).toLocaleDateString("fr-FR", { timeZone: FUSEAU });
}

// Date du jour au format AAAA-MM-JJ dans le fuseau du Benin (la locale sv-SE
// donne ce format) : date_fin est une date sans heure, comparee en texte.
function aujourdhui(): string {
  return new Date().toLocaleDateString("sv-SE", { timeZone: FUSEAU });
}

function Cadre({ children }: { children: ReactNode }) {
  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="mx-auto w-[90%] max-w-[600px] flex-1 py-6">
        <h2 className="text-2xl font-bold">Mon espace</h2>
        {children}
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

export default async function PageEspace() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/connexion");

  const { data: profil, error: erreurProfil } = await supabase
    .from("profils")
    .select(
      "nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id, statut, matricule, valide_le",
    )
    .eq("id", user.id)
    .maybeSingle();

  if (erreurProfil) {
    return (
      <Cadre>
        <p className={`${ligne} font-bold text-[red]`}>
          Impossible d&apos;afficher votre espace pour le moment. Veuillez réessayer plus tard.
        </p>
      </Cadre>
    );
  }
  if (!profil) {
    return (
      <Cadre>
        <p className={`${ligne} font-bold text-[red]`}>Utilisateur introuvable.</p>
      </Cadre>
    );
  }
  // Seul un membre valide a un espace : les autres voient la page de statut.
  if (profil.statut !== "valide") redirect("/attente");

  const [departementRes, communeRes, adhesionRes] = await Promise.all([
    supabase.from("departements").select("nom").eq("id", profil.departement_id).maybeSingle(),
    supabase.from("communes").select("nom").eq("id", profil.commune_id).maybeSingle(),
    supabase
      .from("adhesions")
      .select("type, annee, date_debut, date_fin")
      .eq("profil_id", user.id)
      .order("date_fin", { ascending: false })
      .limit(1)
      .maybeSingle(),
  ]);

  if (adhesionRes.error) {
    return (
      <Cadre>
        <p className={`${ligne} font-bold text-[red]`}>
          Impossible d&apos;afficher votre espace pour le moment. Veuillez réessayer plus tard.
        </p>
      </Cadre>
    );
  }

  const adhesion = adhesionRes.data;
  const echue = adhesion !== null && adhesion.date_fin < aujourdhui();

  return (
    <Cadre>
      <section className="mt-5 rounded-[10px] border border-[#ccc] bg-white p-5">
        <p className="text-sm text-[#888]">Matricule</p>
        <p className="text-2xl font-bold text-primary">
          {profil.matricule ?? "En cours d'attribution"}
        </p>
        <p className={ligne}>
          <strong>Nom :</strong> {profil.nom} {profil.prenom}
        </p>
        <p className={ligne}>
          <strong>Email :</strong> {profil.email}
        </p>
        <p className={ligne}>
          <strong>Téléphone :</strong> {profil.telephone}
        </p>
        <p className={ligne}>
          <strong>Profession :</strong> {profil.profession}
        </p>
        <p className={ligne}>
          <strong>Établissement :</strong> {profil.etablissement}
        </p>
        <p className={ligne}>
          <strong>Département :</strong> {departementRes.data?.nom ?? "-"}
        </p>
        <p className={ligne}>
          <strong>Commune :</strong> {communeRes.data?.nom ?? "-"}
        </p>
        {profil.valide_le && (
          <p className={ligne}>
            <strong>Membre depuis le :</strong> {formaterDate(profil.valide_le)}
          </p>
        )}
      </section>

      <Link href="/espace/cotisation" className="mt-5 block rounded-md bg-primary px-[25px] py-3 text-center text-white">Ma cotisation</Link>
      <h3 className="mt-6 text-xl font-semibold text-primary">Adhésion</h3>
      {adhesion ? (
        <>
          <p className={ligne}>
            <strong>Type :</strong> {TYPES_ADHESION[adhesion.type]}
          </p>
          {adhesion.annee !== null && (
            <p className={ligne}>
              <strong>Année :</strong> {adhesion.annee}
            </p>
          )}
          <p className={ligne}>
            <strong>Période :</strong> du {formaterDate(adhesion.date_debut)} au{" "}
            {formaterDate(adhesion.date_fin)}
          </p>
          <p className={`${ligne} font-bold ${echue ? "text-[red]" : "text-success"}`}>
            {echue ? "Adhésion échue" : "Adhésion à jour"}
          </p>
        </>
      ) : (
        <p className={ligne}>Aucune adhésion enregistrée.</p>
      )}

      <p className="mt-6 text-sm text-gray-600">
        Votre carte d&apos;adhérent, avec votre photo, sera disponible prochainement.
      </p>
    </Cadre>
  );
}
