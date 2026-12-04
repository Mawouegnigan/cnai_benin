"use client";

import { useState } from "react";

export default function ChampMotDePasse({
  name,
  placeholder,
  etiquette,
  autoComplete = "new-password",
  className = "",
}: {
  name: string;
  placeholder: string;
  etiquette: string;
  autoComplete?: string;
  className?: string;
}) {
  const [visible, setVisible] = useState(false);

  return (
    <div className="relative">
      <input
        type={visible ? "text" : "password"}
        name={name}
        placeholder={placeholder}
        aria-label={etiquette}
        autoComplete={autoComplete}
        required
        className={`${className} pr-11`}
      />
      <button
        type="button"
        onClick={() => setVisible(!visible)}
        aria-label={visible ? "Masquer le mot de passe" : "Afficher le mot de passe"}
        aria-pressed={visible}
        className="absolute right-2.5 top-1/2 -translate-y-1/2 cursor-pointer text-lg"
      >
        {visible ? "🙈" : "👁️"}
      </button>
    </div>
  );
}