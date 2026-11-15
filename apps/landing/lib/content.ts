import type { FaviconName } from "@/components/ui/favicon";

/**
 * Who may appear on the page. A third party website (its picture, name, logo, favicon, domain, fonts or palette)
 * appears only through a cleared slot. Uncleared slots render their fallback: nothing in a build, and a dashed
 * placeholder under `next dev` (components/ui/content-slot.tsx). A production build fails while a slot that is
 * not optional is not cleared (test/launch.test.mjs).
 *
 * - owned: DesignCheer owns it.
 * - permission: written permission is recorded (who, date, evidence).
 * - anonymous: a crop with no logo, name, domain or recognisable product text, checked by the founder.
 * - nominative: a product's own mark used only to name that product, kept by the founder's decision.
 * - needs-permission: waits on someone outside.
 * - pending-decision: waits on the founder.
 */
export type Clearance = "owned" | "permission" | "anonymous" | "nominative" | "needs-permission" | "pending-decision";

export type SlotId =
  | "designcheer.site"
  | "designcheer.photo"
  | "designcheer.work"
  | "arrivals.site2"
  | "arrivals.site3"
  | "kinds.posts"
  | "hero.aiApps"
  | "capture.pending"
  | "legacy.sites";

export type Slot = {
  id: SlotId;
  what: string;
  status: Clearance;
  /** True when the page reads right without it. A production build fails on a slot that is not cleared and not optional. */
  optional: boolean;
  /** For permission: who, the date, and where the email or PDF is kept. */
  who?: string;
  date?: string;
  evidence?: string;
  /** What the page shows instead while it is not cleared. */
  fallback: string;
  note?: string;
};

export const SLOTS: Record<SlotId, Slot> = {
  "designcheer.site": {
    id: "designcheer.site",
    what: "designcheer.com pages, favicon, fonts and palette",
    status: "owned",
    optional: false,
    fallback: "",
  },
  "designcheer.photo": {
    id: "designcheer.photo",
    what: "the hero TV photograph inside saves of designcheer.com",
    status: "pending-decision",
    optional: false,
    fallback: "none: the capture waits",
    note: "Open question 2: does DesignCheer own the photograph, or may it be shown in a product demo?",
  },
  "designcheer.work": {
    id: "designcheer.work",
    what: "the Selected work cards on designcheer.com (Sunvale, Openhand, Beacon)",
    status: "pending-decision",
    optional: true,
    fallback: "never captured either way",
    note: "Labelled Concept on the live site, 15 Nov 2026. Set to owned with that note once the founder confirms.",
  },
  "arrivals.site2": {
    id: "arrivals.site2",
    what: "a second site in Save from any page",
    status: "needs-permission",
    optional: true,
    fallback: "Save from any page shows DesignCheer saves only",
  },
  "arrivals.site3": {
    id: "arrivals.site3",
    what: "a third site in Save from any page",
    status: "needs-permission",
    optional: true,
    fallback: "Save from any page shows DesignCheer saves only",
  },
  "kinds.posts": {
    id: "kinds.posts",
    what: "a DesignCheer post for the Posts and videos tab, with the platform mark the app draws",
    status: "pending-decision",
    optional: true,
    fallback: "the Posts and videos tab is left out",
  },
  "hero.aiApps": {
    id: "hero.aiApps",
    what: "the Claude, ChatGPT, Gemini and Cursor logos in the hero pill",
    status: "nominative",
    optional: true,
    date: "15 Nov 2026",
    fallback: "the pill shows your AI alone",
    note: "Founder decision 15 Nov 2026 (open question 4): left as they are today.",
  },
  "capture.pending": {
    id: "capture.pending",
    what: "the real captures of the app and the extension (work item L3)",
    status: "pending-decision",
    optional: true,
    fallback: "the stage keeps its height and shows nothing",
    note: "Cleared by lib/captured.json, not here: components show the captured media once capturedAt is set.",
  },
  "legacy.sites": {
    id: "legacy.sites",
    what: "third party sites in the sections the redesign removes (work item L7)",
    status: "needs-permission",
    optional: true,
    fallback: "nothing",
    note: "No permission was asked; these marks leave the page with their sections.",
  },
};

const CLEARED: ReadonlySet<Clearance> = new Set<Clearance>(["owned", "permission", "anonymous", "nominative"]);

/** True when the slot may show its real content. */
export function isCleared(id: SlotId): boolean {
  return CLEARED.has(SLOTS[id].status);
}

/** The slot that clears each favicon. */
export const FAVICON_SLOT: Record<FaviconName, SlotId> = {
  claude: "hero.aiApps",
  chatgpt: "hero.aiApps",
  gemini: "hero.aiApps",
  cursor: "hero.aiApps",
  linear: "legacy.sites",
  stripe: "legacy.sites",
  framer: "legacy.sites",
  vercel: "legacy.sites",
  arc: "legacy.sites",
  raycast: "legacy.sites",
  arena: "legacy.sites",
  substack: "legacy.sites",
  x: "legacy.sites",
  instagram: "legacy.sites",
  youtube: "legacy.sites",
  threads: "legacy.sites",
  linkedin: "legacy.sites",
  tiktok: "legacy.sites",
};
