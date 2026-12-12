"use client";

import Link from "next/link";
import ChampMotDePasse from "@/components/ChampMotDePasse";
import { useActionState, useState } from "react";
import { inscrire } from "./actions";
import { ETAT_INITIAL, PROFESSIONS } from "./constantes";

type Departement = { id: number; nom: string };
type Commune = { id: number; departement_id: number; nom: string };
type Petition = { id: number; titre: string; texte: string };

const champ = "w-full rounded-[5px] border border-[#ccc] p-2.5 text-base";

function formaterMontant(montant: number): string {
  return String(montant).replace(/\B(?=(\d{3})+(?!\d))/g, "\u00a0");
}

export default function FormulaireInscription({
  departements,
  communes,
  montantFcfa,
  petition,
}: {
  departements: Departement[];
  communes: Commune[];
  montantFcfa: number | null;
  petition: Petition | null;
}) {
  const [etat, action, enCours] = useActionState(inscrire, ETAT_INITIAL);
  const [departement, setDepartement] = useState("");
  const v = etat.valeurs;
  const communesDuDepartement = communes.filter(
    (c) => String(c.departement_id) === departement,
  );

  return (
    <div className="px-4">
      <form
        action={action}
        className="mx-auto my-[30px] grid max-w-[400px] gap-[15px] rounded-[10px] bg-white p-[25px] text-center shadow-[0_6px_15px_rgba(0,0,0,0.1)]"
      >
        <h2 className="text-2xl font-bold">Inscription</h2>

        {etat.erreur && (
          <p className="text-center font-bold text-[red]" role="alert">
            {etat.erreur}
          </p>
        )}

        <input type="text" name="nom" placeholder="Nom" aria-label="Nom" defaultValue={v.nom} required className={champ} />
        <input type="text" name="prenom" placeholder="Prénom" aria-label="Prénom" defaultValue={v.prenom} required className={champ} />
        <input type="email" name="email" placeholder="Email" aria-label="Email" defaultValue={v.email} required className={champ} />
        <input type="text" name="telephone" placeholder="Téléphone" aria-label="Téléphone" defaultValue={v.telephone} required className={champ} />

        <select
          name="departement"
          aria-label="Département"
          defaultValue={v.departement ?? ""}
          onChange={(e) => setDepartement(e.target.value)}
          required
          className={champ}
        >
          <option value="">-- Département --</option>
          {departements.map((d) => (
            <option key={d.id} value={d.id}>
              {d.nom}
            </option>
          ))}
        </select>

        <select
          key={departement}
          name="commune"
          aria-label="Commune"
          defaultValue={v.commune ?? ""}
          required
          className={champ}
        >
          <option value="">-- Commune --</option>
          {communesDuDepartement.map((c) => (
            <option key={c.id} value={c.id}>
              {c.nom}
            </option>
          ))}
        </select>

        <input type="text" name="etablissement" placeholder="Établissement" aria-label="Établissement" defaultValue={v.etablissement} required className={champ} />

        <select name="profession" aria-label="Profession" defaultValue={v.profession ?? ""} required className={champ}>
          <option value="">-- Profession --</option>
          {PROFESSIONS.map((p) => (
            <option key={p} value={p}>
              {p}
            </option>
          ))}
        </select>

        <ChampMotDePasse name="password" placeholder="Mot de passe" etiquette="Mot de passe" className={champ} />
        <ChampMotDePasse name="confirm" placeholder="Confirmer" etiquette="Confirmer le mot de passe" className={champ} />

        {petition && (
          <div className="grid gap-2 text-left">
            <h3 className="font-bold">{petition.titre}</h3>
            <div className="max-h-48 overflow-y-auto whitespace-pre-line rounded-[5px] border border-[#ccc] bg-[#fafafa] p-2.5 text-sm">
              {petition.texte}
            </div>
            <input type="hidden" name="petition_id" value={petition.id} />
            <label className="flex items-start gap-2 text-sm">
              <input type="checkbox" name="petition_signee" required className="mt-1" />
              <span>Je signe cette pétition.</span>
            </label>
          </div>
        )}

        <button
          type="submit"
          disabled={enCours}
          className="cursor-pointer rounded-[5px] bg-[#FF8C00] px-5 py-3 text-base text-white transition hover:opacity-80 disabled:opacity-60"
        >
          {enCours ? "Inscription..." : "S'inscrire"}
        </button>

        <div className="mt-5 rounded-[10px] border-l-[5px] border-primary bg-[#e6f0fa] p-[15px] text-left">
          <h3 className="font-bold">💳 Paiement obligatoire</h3>
          <p>L&apos;inscription ne sera validée qu&apos;après paiement des frais d&apos;adhésion.</p>
          {montantFcfa !== null && (
            <p>
              <strong>Montant :</strong> {formaterMontant(montantFcfa)} FCFA
            </p>
          )}
        </div>

        <p className="text-center">
          Déjà un compte ?{" "}
          <Link href="/connexion" className="font-semibold text-primary underline">
            Se connecter
          </Link>
        </p>
      </form>
    </div>
  );
}