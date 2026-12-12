import { lireSession } from "@/lib/session";
import MenuEntete from "./MenuEntete";

export default async function Header() {
  const { connecte, estAdminNational } = await lireSession();

  return <MenuEntete connecte={connecte} estAdminNational={estAdminNational} />;
}