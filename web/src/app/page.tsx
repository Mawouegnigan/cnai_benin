import ActualitesRecentes, {
  type Actualite,
} from "@/components/ActualitesRecentes";
import AnnonceBande, {
  type AnnonceAffichee,
} from "@/components/AnnonceBande";
import BoutonFlottant from "@/components/BoutonFlottant";
import Footer from "@/components/Footer";
import Header from "@/components/Header";
import Hero from "@/components/Hero";
import Statistiques from "@/components/Statistiques";
import { creerClientServeur } from "@/lib/supabase/serveur";

export const dynamic = "force-dynamic";

export default async function Home() {
  const supabase = await creerClientServeur();

  const [resAnnonces, resActus] = await Promise.all([
    supabase
      .from("annonces")
      .select("id, texte, lien, ordre, created_at")
      .eq("active", true)
      .order("ordre", { ascending: true })
      .order("created_at", { ascending: true }),
    supabase
      .from("actualites")
      .select("id, titre, publiee_le, type_media, fichier_path")
      .eq("publiee", true)
      .order("publiee_le", { ascending: false })
      .limit(6),
  ]);

  const annonces: AnnonceAffichee[] = (resAnnonces.data ?? []).map((a) => ({
    id: a.id,
    texte: a.texte,
    lien: a.lien,
  }));

  const urlBase = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const actus: Actualite[] = (resActus.data ?? []).map((a) => ({
    id: a.id,
    titre: a.titre,
    date_publication: a.publiee_le ?? "",
    media:
      a.type_media === "image" && a.fichier_path
        ? `${urlBase}/storage/v1/object/public/actualites/${a.fichier_path}`
        : null,
  }));

  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <Hero />
      <AnnonceBande annonces={annonces} />
      <main className="flex-1">
        <ActualitesRecentes actus={actus} />
        <Statistiques nbActus={actus.length} />
      </main>
      <BoutonFlottant />
      <Footer />
    </div>
  );
}