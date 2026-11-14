// The picker shortcut, shown as the user set it in chrome://extensions/shortcuts.
//
// The default is ⌃ ⇧ C on a Mac (MacCtrl+Shift+C in the manifest). Option
// shortcuts type a character on most Mac layouts (⌥ C is ç), so they either
// steal that character in text fields or never fire.

export const PICKER_COMMAND = 'start-picker';

const MAC_SYMBOLS = /^[⌃⌥⇧⌘]+/;

/**
 * Chrome gives "⌃⇧C" on a Mac and "Ctrl+Shift+C" elsewhere. Returns the keys
 * with a space between each, "⌃ ⇧ C" or "Ctrl Shift C", or null when no
 * shortcut is set.
 */
export function formatShortcut(raw: string | null | undefined): string | null {
  const text = (raw ?? '').trim();
  if (!text) return null;
  const mods = text.match(MAC_SYMBOLS)?.[0];
  if (mods) {
    const key = text.slice(mods.length).trim();
    return [...mods, ...(key ? [key] : [])].join(' ');
  }
  return text
    .split('+')
    .map((k) => k.trim())
    .filter(Boolean)
    .join(' ');
}

/** Reads the shortcut. Works in the popup and the service worker, not in content scripts. */
export async function pickerShortcut(): Promise<string | null> {
  try {
    const commands = await chrome.commands.getAll();
    return formatShortcut(commands.find((c) => c.name === PICKER_COMMAND)?.shortcut);
  } catch {
    return null;
  }
}
