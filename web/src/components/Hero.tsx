import Image from "next/image";

export default function Hero() {
  return (
    <div className="px-4">
      <section className="mx-auto my-[25px] flex max-w-[1200px] flex-col items-center gap-8 rounded-2xl bg-gradient-to-br from-[#cce7ff] to-[#eaf4ff] px-5 py-10 text-center shadow-[0_10px_30px_rgba(0,0,0,0.08)] transition hover:shadow-[0_15px_40px_rgba(0,0,0,0.12)] lg:flex-row lg:justify-between lg:gap-[50px] lg:px-10 lg:py-[60px] lg:text-left">
        <div className="flex min-w-[220px] flex-col items-center justify-center text-center">
          <Image
            src="/logo_creuset.jpeg"
            alt="Logo CNAI"
            width={110}
            height={110}
            priority
            className="mb-2.5 h-auto w-[110px] rounded-xl shadow-[0_5px_15px_rgba(0,0,0,0.15)] transition-transform duration-300 hover:scale-105"
          />
          <h3 className="m-0 text-[1.15rem] font-semibold leading-[1.3] text-primary">
            Aspirant ! lutte pour ta carrière
          </h3>
        </div>

        <div className="flex-1">
          <h2 className="mb-2.5 text-[1.4rem] text-primary lg:text-[1.6rem]">
            Le Creuset CNAI-Bénin
          </h2>
          <p className="text-base leading-[1.6] text-[#333] lg:text-[1.05rem]">
            Organisation engagée pour la défense et l&apos;accompagnement des
            membres. Nous construisons un groupe ambitieux et solidaire.
          </p>
        </div>
      </section>
    </div>
  );
}