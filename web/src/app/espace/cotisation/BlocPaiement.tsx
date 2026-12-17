import { creerClientServeur } from "@/lib/supabase/serveur";
import FormulaireCotisation from "./FormulaireCotisation";

type Props = { profilId: string; mensualite: number };

export default async function BlocPaiement({ profilId, mensualite }: Props) {
  const supabase = await creerClientServeur();
  const { data, error } = await supabase
    .from("paiements")
    .select("montant_fcfa, nb_mois, mode_simulation")
    .eq("profil_id", profilId)
    .eq("type", "cotisation")
    .eq("statut", "en_attente")
    .maybeSingle();

  if (error) {
    return (
      <p className="mt-3 font-bold text-[red]">
        Le paiement en ligne est momentanément indisponible. Veuillez réessayer plus tard.
      </p>
    );
  }

  const enAttente =
    data && data.nb_mois !== null
      ? {
          nbMois: data.nb_mois,
          montant: data.montant_fcfa,
          simulation: data.mode_simulation,
        }
      : null;

  return <FormulaireCotisation mensualite={mensualite} enAttente={enAttente} />;
}
