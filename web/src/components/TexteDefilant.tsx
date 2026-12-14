"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import type { TexteOfficiel } from "@/contenu/textes/types";
import ContenuTexte from "./ContenuTexte";

const MARGE = 8;

type Props = {
  texte: TexteOfficiel;
  quandLu?: () => void;
};

export default function TexteDefilant({ texte, quandLu }: Props) {
  const boite = useRef<HTMLDivElement>(null);
  const signale = useRef(false);
  const [lu, setLu] = useState(false);

  const verifier = useCallback(() => {
    const el = boite.current;
    if (!el) return;
    if (el.scrollTop + el.clientHeight >= el.scrollHeight - MARGE) {
      setLu(true);
      if (!signale.current) {
        signale.current = true;
        quandLu?.();
      }
    }
  }, [quandLu]);

  useEffect(() => {
    verifier();
    window.addEventListener("resize", verifier);
    return () => window.removeEventListener("resize", verifier);
  }, [verifier]);

  return (
    <div>
      <div
        ref={boite}
        onScroll={verifier}
        role="region"
        tabIndex={0}
        aria-label={`Texte à lire : ${texte.titre}`}
        className="max-h-96 overflow-y-auto rounded-lg border border-gray-300 bg-white p-4 focus:outline-none focus:ring-2 focus:ring-primary"
      >
        <ContenuTexte texte={texte} />
      </div>
      <p
        aria-live="polite"
        className={`mt-2 text-sm ${lu ? "font-semibold text-primary" : "text-gray-600"}`}
      >
        {lu
          ? "Lecture terminée."
          : "Faites défiler jusqu’à la fin du texte pour pouvoir l’accepter."}
      </p>
    </div>
  );
}
