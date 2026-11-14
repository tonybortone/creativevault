// Small settings kept in chrome.storage.local. Nothing here leaves the Mac.

export interface Settings {
  firstRunDone: boolean;
  /** Folder of the space used last, listed first in the Save to picker. */
  lastSpace: string | null;
}

const DEFAULTS: Settings = { firstRunDone: false, lastSpace: null };

export async function getSettings(): Promise<Settings> {
  const stored = await chrome.storage.local.get(Object.keys(DEFAULTS));
  return { ...DEFAULTS, ...(stored as Partial<Settings>) };
}

export async function setSettings(patch: Partial<Settings>): Promise<void> {
  await chrome.storage.local.set(patch);
}
