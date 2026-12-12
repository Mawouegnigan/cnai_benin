import { creerClientServeur } from "@/lib/supabase/serveur";

export type PetitionActive = { id: number; titre: string; texte: string };

export type LecturePetition =
  | { ok: true; petition: PetitionActive | null }
  | { ok: false };

// Lit la petition active par la fonction publique petitions_publiques().
// ok: false = lecture impossible (a ne jamais confondre avec "aucune petition").
export async function lirePetitionActive(): Promise<LecturePetition> {
  const supabase = await creerClientServeur();
  const { data, error } = await supabase.rpc("petitions_publiques");
  if (error) {
    console.error("petitions_publiques :", error.code);
    return { ok: false };
  }
  const active = (data ?? []).find((p) => p.active);
  if (!active) return { ok: true, petition: null };
  return {
    ok: true,
    petition: { id: active.id, titre: active.titre, texte: active.texte },
  };
}
