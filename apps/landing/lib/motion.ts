/**
 * Motion tokens from MOTION-AND-BUILD-SPEC.md, section 2.
 * One spring for every move. Text never bounces. Only transform, opacity and filter animate.
 */
export const spring = { type: "spring", stiffness: 300, damping: 30, mass: 1 } as const;

/** Softer settle for the app icon in Get started (spring 300, 20). */
export const softBounce = { type: "spring", stiffness: 300, damping: 20, mass: 1 } as const;

/** Fades: 240 ms, ease out. */
export const fade = { duration: 0.24, ease: [0, 0, 0.58, 1] } as const;

/** 60 ms between siblings. */
export const stagger = 0.06;

/** Scroll reveals rise 24 px and play once when 20 percent is in view. */
export const reveal = { y: 24, amount: 0.2 } as const;

/** Reduced motion: everything fades in over 150 ms, nothing travels. */
export const reducedFade = { duration: 0.15 } as const;
