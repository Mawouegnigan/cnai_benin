"use client";

import { useActionState, useState, type ChangeEvent } from "react";
import {
  PHOTO_MESSAGE_TAILLE,
  PHOTO_TAILLE_MAX,
  PHOTO_TYPES_ACCEPTES,
} from "@/lib/photo";
import { changerPhoto, type EtatPhoto } from "./actions";

const ETAT_INITIAL: EtatPhoto = { erreur: null, succes: false };

export default function FormulairePhoto({ aPhoto }: { aPhoto: boolean }) {
  const [etat, action, enCours] = useActionState(changerPhoto, ETAT_INITIAL);
  const [erreurLocale, setErreurLocale] = useState<string | null>(null);

  // Controle de confort : le serveur reverifie la taille et le vrai type.
  function surChoix(e: ChangeEvent<HTMLInputElement>) {
    const fichier = e.target.files?.[0];
    if (fichier && fichier.size > PHOTO_TAILLE_MAX) {
      setErreurLocale(PHOTO_MESSAGE_TAILLE);
      e.target.value = "";
    } else {
      setErreurLocale(null);
    }
  }

  const erreur = erreurLocale ?? etat.erreur;

  return (
    <form action={action} className="mt-4">
      <label htmlFor="photo" className="block font-semibold">
        {aPhoto ? "Changer ma photo" : "Ajouter ma photo"}
      </label>
      <input
        id="photo"
        name="photo"
        type="file"
        accept={PHOTO_TYPES_ACCEPTES}
        onChange={surChoix}
        className="mt-2 block w-full text-sm"
      />
      <p className="mt-1 text-sm text-[#888]">JPEG, PNG ou WebP, 2 Mo maximum.</p>
      <button
        type="submit"
        disabled={enCours}
        className="mt-3 rounded-md bg-primary px-[25px] py-3 text-white disabled:opacity-60"
      >
        {enCours ? "Envoi en cours..." : aPhoto ? "Changer ma photo" : "Enregistrer ma photo"}
      </button>
      {erreur && (
        <p role="alert" className="mt-2 font-bold text-[red]">
          {erreur}
        </p>
      )}
      {!erreur && etat.succes && (
        <p role="status" className="mt-2 font-bold text-success">
          Photo enregistrée.
        </p>
      )}
    </form>
  );
}
