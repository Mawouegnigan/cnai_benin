export default function AnnonceBande() {
  const message =
    "📢 Informations officielles CNAI-Bénin — Actualités, formations et opportunités 📢";
  return (
    <div className="my-[15px] overflow-hidden bg-primary p-2.5 text-white" role="note">
      <div className="annonce-defile whitespace-nowrap">
        <span className="px-8">{message}</span>
        <span className="px-8" aria-hidden="true">
          {message}
        </span>
        <span className="px-8" aria-hidden="true">
          {message}
        </span>
        <span className="px-8" aria-hidden="true">
          {message}
        </span>
      </div>
    </div>
  );
}