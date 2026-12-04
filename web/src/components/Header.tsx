import { creerClientServeur } from "@/lib/supabase/serveur";
import MenuEntete from "./MenuEntete";

export default async function Header() {
  const supabase = await creerClientServeur();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  return <MenuEntete connecte={user !== null} />;
}