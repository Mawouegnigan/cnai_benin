function Cercle({ valeur, libelle }: { valeur: string; libelle: string }) {
  return (
    <div className="flex h-40 w-40 flex-col items-center justify-center rounded-full bg-gradient-to-br from-primary to-[#1E90FF] text-white shadow-[0_10px_20px_rgba(0,0,0,0.15)] transition-transform duration-300 hover:scale-105 lg:h-[140px] lg:w-[140px]">
      <div className="text-[2.2rem] font-bold lg:text-[2rem]">{valeur}</div>
      <div className="mt-2 text-[0.95rem] opacity-90">{libelle}</div>
    </div>
  );
}

export default function Statistiques({ nbActus = 0 }: { nbActus?: number }) {
  return (
    <section className="mx-auto my-[50px] text-center">
      <h2 className="text-2xl font-bold text-primary">Statistiques CNAI</h2>
      <div className="mt-[30px] flex flex-col items-center justify-center gap-[25px] lg:flex-row lg:gap-[60px]">
        <Cercle valeur="384+" libelle="Membres" />
        <Cercle valeur={String(nbActus)} libelle="Actualités" />
      </div>
    </section>
  );
}