"use client";

import { useRouter } from "next/navigation";
import { useEffect } from "react";

export default function RedirectionDiffere({ cible, delaiMs }: { cible: string; delaiMs: number }) {
  const router = useRouter();

  useEffect(() => {
    const minuteur = setTimeout(() => router.replace(cible), delaiMs);
    return () => clearTimeout(minuteur);
  }, [router, cible, delaiMs]);

  return null;
}