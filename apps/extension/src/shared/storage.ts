// Small settings kept in chrome.storage.local. Nothing here leaves the Mac.

/**
 * The version of what the consent screen says. Raise it when what the
 * extension reads or keeps changes, so everyone is asked again.
 */
export const CONSENT_VERSION = 1;

export interface Settings {
  firstRunDone: boolean;
  /** Folder of the space used last, listed first in the Save to picker. */
  lastSpace: string | null;
  /** The version of the consent screen the person agreed to, or null when they have not. */
  consent: number | null;
}

const DEFAULTS: Settings = { firstRunDone: false, lastSpace: null, consent: null };

export async function getSettings(): Promise<Settings> {
  const stored = await chrome.storage.local.get(Object.keys(DEFAULTS));
  return { ...DEFAULTS, ...(stored as Partial<Settings>) };
}

export async function setSettings(patch: Partial<Settings>): Promise<void> {
  await chrome.storage.local.set(patch);
}

/** True when the person agreed to what the consent screen says now. */
export function consented(settings: Pick<Settings, 'consent'>): boolean {
  return typeof settings.consent === 'number' && settings.consent >= CONSENT_VERSION;
}

/** True when the person agreed: read from storage, for the places that start reading a page. */
export async function hasConsent(): Promise<boolean> {
  return consented(await getSettings());
}
