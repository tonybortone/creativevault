import { Hero } from "@/components/hero/hero";
import { MotionProvider } from "@/components/motion/motion-provider";
import { SiteNav } from "@/components/nav/site-nav";
import { GetStarted } from "@/components/sections/get-started";
import { HowItWorks } from "@/components/sections/how-it-works";
import { Pricing } from "@/components/sections/pricing";
import { PrivateByDesign } from "@/components/sections/private-by-design";
import { Problem } from "@/components/sections/problem";
import { Questions } from "@/components/sections/questions";
import { SiteFooter } from "@/components/sections/site-footer";
import { Sources } from "@/components/sections/sources";
import { WhatYouCanSave } from "@/components/sections/what-you-can-save";
import { YourAi } from "@/components/sections/your-ai";
import { FAQ } from "@/lib/faq";
import { SITE_DESCRIPTION, SITE_NAME, SITE_URL } from "@/lib/site";

/** Structured data: the product and the questions, for search results. */
function JsonLd() {
  const data = [
    {
      "@context": "https://schema.org",
      "@type": "SoftwareApplication",
      name: SITE_NAME,
      url: SITE_URL,
      description: SITE_DESCRIPTION,
      applicationCategory: "DesignApplication",
      operatingSystem: "macOS",
      offers: { "@type": "Offer", price: "49", priceCurrency: "EUR", description: "Free for the first 20 saves, then 49 € once." },
      publisher: { "@type": "Organization", name: "DesignCheer" },
    },
    {
      "@context": "https://schema.org",
      "@type": "FAQPage",
      mainEntity: FAQ.map((f) => ({
        "@type": "Question",
        name: f.q,
        acceptedAnswer: { "@type": "Answer", text: f.a },
      })),
    },
  ];
  return <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(data) }} />;
}

export default function Home() {
  return (
    <MotionProvider>
      <a
        href="#main"
        className="type-label sr-only rounded-pill bg-inverse px-4 py-3 text-on-inverse focus:not-sr-only focus:fixed focus:left-3 focus:top-3 focus:z-[60] focus:inline-flex focus:min-h-11 focus:items-center"
      >
        Skip to content
      </a>
      <SiteNav />
      <main id="main" tabIndex={-1} className="outline-none">
        <Hero />
        <Sources />
        <Problem />
        <WhatYouCanSave />
        <HowItWorks />
        <YourAi />
        <PrivateByDesign />
        <Pricing />
        <Questions />
        <GetStarted />
      </main>
      <SiteFooter />
      <JsonLd />
    </MotionProvider>
  );
}
