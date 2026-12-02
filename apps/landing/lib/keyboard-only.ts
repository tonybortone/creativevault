/**
 * A control only keyboard users see: invisible and out of the pointer's way, and shown while it has keyboard focus.
 * The page's Pause controls use it, since the founder asked on 2 Dec 2026 for no buttons in sight around the page.
 * WCAG 2.2.2 still has its mechanism for keyboard and screen reader users, the Sections and Animations videos also
 * pause and play with a click, and visitors who ask for reduced motion get a still page anyway.
 */
export const KEYBOARD_ONLY = "pointer-events-none opacity-0 focus-visible:pointer-events-auto focus-visible:opacity-100";
