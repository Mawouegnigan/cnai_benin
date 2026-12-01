import Link from "next/link";

export default function BoutonFlottant() {
  return (
    <Link
      href="/inscription"
      className="fixed bottom-[25px] right-[25px] z-[999] rounded-full bg-accent px-4 py-3 text-[0.9rem] font-bold text-white shadow-[0_5px_15px_rgba(0,0,0,0.3)] hover:bg-accent-hover lg:px-5 lg:py-[15px] lg:text-base"
    >
      Devenir membre
    </Link>
  );
}