import { Favicon, type FaviconName } from "@/components/ui/favicon";

const SITES: Array<{ domain: string; icon: FaviconName }> = [
  { domain: "linear.app", icon: "linear" },
  { domain: "stripe.com", icon: "stripe" },
  { domain: "framer.com", icon: "framer" },
  { domain: "vercel.com", icon: "vercel" },
  { domain: "arc.net", icon: "arc" },
  { domain: "raycast.com", icon: "raycast" },
  { domain: "are.na", icon: "arena" },
  { domain: "substack.com", icon: "substack" },
  { domain: "x.com", icon: "x" },
  { domain: "instagram.com", icon: "instagram" },
  { domain: "youtube.com", icon: "youtube" },
  { domain: "threads.net", icon: "threads" },
  { domain: "linkedin.com", icon: "linkedin" },
  { domain: "tiktok.com", icon: "tiktok" },
];

function Pill({ domain, icon }: { domain: string; icon: FaviconName }) {
  return (
    <li className="flex shrink-0 items-center gap-2 rounded-pill border border-line bg-card py-1.5 pl-1.5 pr-3.5">
      <Favicon name={icon} size={24} radius={6} />
      <span className="type-label font-normal text-fg-2 md:type-body md:text-[15px]">{domain}</span>
    </li>
  );
}

/**
 * Sources marquee: sites people save from (sources, never customers).
 * Two copies of the pills move by half the track width in 24 s, then loop. Pauses on hover and focus.
 * Reduced motion: a static row. The second copy is hidden from assistive technology.
 */
export function Sources() {
  return (
    <section aria-labelledby="sources-title" className="flex flex-col items-center gap-3.5 pb-3 pt-7 md:gap-[22px] md:pb-6 md:pt-14">
      <h2 id="sources-title" className="type-caption px-5 text-center text-fg-3 md:type-label md:font-normal">
        Save from any site you visit, like these
      </h2>
      {/* Focusable so keyboard and touch users can pause it too (WCAG 2.2.2). */}
      <div
        tabIndex={0}
        role="region"
        aria-label="Example sites. Focus or hover to pause."
        className="marquee marquee-mask w-full overflow-hidden rounded-[8px] py-0.5"
      >
        <div className="marquee-track flex w-max">
          <ul className="flex shrink-0 gap-3 pr-3">
            {SITES.map((s) => (
              <Pill key={s.domain} {...s} />
            ))}
          </ul>
          <ul aria-hidden="true" className="flex shrink-0 gap-3 pr-3">
            {SITES.map((s) => (
              <Pill key={s.domain} {...s} />
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}
