import type { ReactNode } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import { creerClientServeur } from "@/lib/supabase/serveur";
import BoutonRenouvellement from "./BoutonRenouvellement";
import FormulairePhoto from "./FormulairePhoto";

export const dynamic = "force-dynamic";
export const metadata = { title: "Mon espace - CNAI-Bénin" };

const ligne = "my-2.5 text-[1.1rem]";
const FUSEAU = "Africa/Porto-Novo";

const TYPES_ADHESION = {
  inscription: "Inscription",
  renouvellement: "Renouvellement",
} as const;

const LIBELLES_QUITTANCE = {
  inscription: "Inscription",
  renouvellement: "Renouvellement",
  cotisation: "Cotisation",
  don: "Don",
} as const;

function formaterDate(date: string): string {
  return new Date(date).toLocaleDateString("fr-FR", { timeZone: FUSEAU });
}

// Date du jour au format AAAA-MM-JJ dans le fuseau du Benin (la locale sv-SE
// donne ce format) : date_fin est une date sans heure, comparee en texte.
function aujourdhui(): string {
  return new Date().toLocaleDateString("sv-SE", { timeZone: FUSEAU });
}

// Premier jour ou le renouvellement est ouvert : date_fin moins le delai.
function ouvertureRenouvellement(dateFin: string, delai: number): string {
  const d = new Date(`${dateFin}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() - delai);
  return d.toISOString().slice(0, 10);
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
      "nom, prenom, email, telephone, profession, etablissement, departement_id, commune_id, statut, matricule, valide_le, photo_path",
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

  const [
    departementRes,
    communeRes,
    adhesionRes,
    situationRes,
    delaiRes,
    quittancesRes,
  ] = await Promise.all([
    supabase.from("departements").select("nom").eq("id", profil.departement_id).maybeSingle(),
    supabase.from("communes").select("nom").eq("id", profil.commune_id).maybeSingle(),
    supabase
      .from("adhesions")
      .select("type, annee, date_debut, date_fin")
      .eq("profil_id", user.id)
      .order("date_fin", { ascending: false })
      .limit(1)
      .maybeSingle(),
    supabase.rpc("ma_situation_cotisation"),
    supabase
      .from("parametres")
      .select("valeur")
      .eq("cle", "delai_renouvellement_jours")
      .maybeSingle(),
    // Filtre sur le proprietaire du paiement : la RLS laisse l'admin national
    // lire toutes les quittances, mais cette liste ne montre que les siennes.
    supabase
      .from("quittances")
      .select(
        "id, numero, type, montant_fcfa, emise_le, mode_simulation, paiements!inner(profil_id)",
      )
      .eq("paiements.profil_id", user.id)
      .order("emise_le", { ascending: false })
      .limit(24),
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
  const quittances = quittancesRes.data ?? [];
  const echue = adhesion !== null && adhesion.date_fin < aujourdhui();

  // Renouvellement : la base reste l'autorite (renouveler_adhesion) ; ici on
  // decide seulement quoi afficher. Si une lecture echoue, rien n'est propose.
  const delai = typeof delaiRes.data?.valeur === "number" ? delaiRes.data.valeur : null;
  const situation = situationRes.data?.[0];
  let renouvellement: "aucun" | "pas_ouvert" | "impayes" | "possible" = "aucun";
  let ouverture: string | null = null;
  if (adhesion && delai !== null && !delaiRes.error && !situationRes.error && situation) {
    ouverture = ouvertureRenouvellement(adhesion.date_fin, delai);
    if (aujourdhui() < ouverture) renouvellement = "pas_ouvert";
    else if (situation.mois_impayes !== 0) renouvellement = "impayes";
    else renouvellement = "possible";
  }

  // Bucket public : l'adresse se deduit du chemin, le nom change a chaque depot.
  const photoUrl = profil.photo_path
    ? supabase.storage.from("photos").getPublicUrl(profil.photo_path).data.publicUrl
    : null;

  return (
    <Cadre>
      <section className="mt-5 rounded-[10px] border border-[#ccc] bg-white p-5 text-center">
        {photoUrl ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={photoUrl}
            alt="Ma photo de profil"
            className="mx-auto h-40 w-40 rounded-full object-cover"
          />
        ) : (
          <div className="mx-auto flex h-40 w-40 items-center justify-center rounded-full border border-dashed border-[#ccc] text-sm text-[#888]">
            Aucune photo
          </div>
        )}
        <FormulairePhoto aPhoto={photoUrl !== null} />
      </section>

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

      {renouvellement === "pas_ouvert" && ouverture && (
        <p className={ligne}>
          Le renouvellement de votre carte ouvrira le {formaterDate(ouverture)}.
        </p>
      )}
      {renouvellement === "impayes" && (
        <p className={ligne}>
          Pour renouveler votre carte, réglez d&apos;abord vos cotisations impayées.{" "}
          <Link href="/espace/cotisation" className="font-semibold text-primary underline">
            Régler mes cotisations
          </Link>
        </p>
      )}
      {renouvellement === "possible" && <BoutonRenouvellement />}{profil.statut === "valide" && adhesion && !echue && (<a href="/espace/carte" target="_blank" rel="noopener" className="mt-5 block rounded-md bg-success px-[25px] py-3 text-center text-white">Ma carte de membre</a>)}

      <section className="mt-6 rounded-[10px] border border-[#ccc] bg-white p-5">
        <h3 className="text-xl font-semibold text-primary">Mes quittances</h3>
        {quittancesRes.error ? (
          <p className={ligne}>Vos quittances sont momentanément indisponibles.</p>
        ) : quittances.length === 0 ? (
          <p className={ligne}>Aucune quittance pour le moment.</p>
        ) : (
          <ul className="mt-2 divide-y divide-[#eee]">
            {quittances.map((q) => (
              <li key={q.id} className="flex items-center justify-between gap-3 py-2.5">
                <div>
                  <p className="font-semibold">
                    {LIBELLES_QUITTANCE[q.type]} - {q.montant_fcfa.toLocaleString("fr-FR")} FCFA
                  </p>
                  <p className="text-sm text-[#888]">
                    {formaterDate(q.emise_le)} - {q.numero}
                    {q.mode_simulation ? " - simulation" : ""}
                  </p>
                </div>
                {/* Lien simple, pas de Link : pas de prefetch, le PDF se genere au clic. */}
                <a
                  href={`/espace/quittance?id=${q.id}`}
                  className="shrink-0 rounded-md bg-primary px-4 py-2 text-white"
                >
                  Télécharger
                </a>
              </li>
            ))}
          </ul>
        )}
      </section>

      <p className="mt-6 text-sm text-gray-600">
        Votre carte d&apos;adhérent, avec votre photo, sera disponible prochainement.
      </p>
    </Cadre>
  );
}
