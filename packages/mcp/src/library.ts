// Reads a CreativeVault library folder (docs/spec.md section 1). Read only:
// nothing here writes, moves or deletes a file.

import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, relative, resolve, sep } from 'node:path';
import { LIBRARY_FILES, type Save } from '@creativevault/core';

/** Where the app puts the library unless the user picked another folder in setup. */
export const DEFAULT_LIBRARY = join(homedir(), 'Library/Mobile Documents/com~apple~CloudDocs/CreativeVault');

export interface Space {
  /** The folder name, which saves name as their space. */
  folder: string;
  /** The name the app shows. */
  name: string;
  colour?: string;
  saves: number;
}

export interface Entry {
  save: Save;
  /** Absolute path of the save folder. */
  dir: string;
  /** The space folder it is in. */
  space: string;
}

function readJSON(path: string): unknown {
  try {
    return JSON.parse(readFileSync(path, 'utf8'));
  } catch {
    return null;
  }
}

/** Where the Mac app keeps this Mac's settings, config.json among them. */
export const APP_SUPPORT = join(homedir(), 'Library/Application Support/CreativeVault');

/** The library folder picked in the app's setup, from its config.json; null before setup or without the app. */
export function chosenLibrary(support = APP_SUPPORT): string | null {
  const config = readJSON(join(support, 'config.json'));
  const path = config && typeof config === 'object' ? (config as { libraryPath?: unknown }).libraryPath : undefined;
  return typeof path === 'string' && path.trim() ? path.trim() : null;
}

function folders(dir: string): string[] {
  try {
    return readdirSync(dir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && !d.name.startsWith('.'))
      .map((d) => d.name)
      .sort();
  } catch {
    return [];
  }
}

function isSave(value: unknown): value is Save {
  const v = value as Partial<Save> | null;
  return Boolean(v && typeof v === 'object' && typeof v.id === 'string' && typeof v.kind === 'string' && typeof v.title === 'string');
}

export class Library {
  readonly root: string;

  constructor(root: string) {
    this.root = resolve(root);
  }

  get spacesDir(): string {
    return join(this.root, LIBRARY_FILES.spaces);
  }

  /** True when the folder looks like a library: it has a spaces folder. */
  exists(): boolean {
    return existsSync(this.spacesDir);
  }

  spaces(): Space[] {
    return folders(this.spacesDir).map((folder) => {
      const info = readJSON(join(this.spacesDir, folder, LIBRARY_FILES.space)) as { name?: unknown; colour?: unknown } | null;
      return {
        folder,
        name: typeof info?.name === 'string' && info.name.trim() ? info.name : folder,
        colour: typeof info?.colour === 'string' ? info.colour : undefined,
        saves: this.saves(folder).length,
      };
    });
  }

  /** The space folder a name or folder name refers to, case and spaces ignored. */
  findSpace(name: string): string | null {
    const key = (s: string) => s.toLowerCase().replace(/[\s_-]+/g, '');
    const wanted = key(name);
    const all = folders(this.spacesDir);
    const direct = all.find((f) => f === name) ?? all.find((f) => key(f) === wanted);
    if (direct) return direct;
    for (const folder of all) {
      const info = readJSON(join(this.spacesDir, folder, LIBRARY_FILES.space)) as { name?: unknown } | null;
      if (typeof info?.name === 'string' && key(info.name) === wanted) return folder;
    }
    return null;
  }

  /** Saves of one space, or of every space, newest first. */
  saves(space?: string): Entry[] {
    const spaces = space ? [space] : folders(this.spacesDir);
    const entries: Entry[] = [];
    for (const s of spaces) {
      const spaceDir = join(this.spacesDir, s);
      for (const folder of folders(spaceDir)) {
        const dir = join(spaceDir, folder);
        const save = readJSON(join(dir, LIBRARY_FILES.save));
        if (isSave(save)) entries.push({ save, dir, space: s });
      }
    }
    return entries.sort((a, b) => String(b.save.createdAt ?? '').localeCompare(String(a.save.createdAt ?? '')));
  }

  find(id: string): Entry | undefined {
    return this.saves().find((e) => e.save.id === id);
  }

  /**
   * The absolute path of a file a save lists, or null when the path leaves the
   * save folder or the file is not there. save.json comes from a synced folder,
   * so its paths are never trusted to stay inside it.
   */
  file(entry: Entry, path: string | undefined): string | null {
    if (!path) return null;
    const full = resolve(entry.dir, path);
    const rel = relative(entry.dir, full);
    if (!rel || rel.startsWith('..') || rel.split(sep).includes('..') || resolve(entry.dir, rel) !== full) return null;
    try {
      return statSync(full).isFile() ? full : null;
    } catch {
      return null;
    }
  }

  /** Files in a folder of the save (results/, board/), in number order. */
  list(entry: Entry, folder: string): string[] {
    const dir = resolve(entry.dir, folder);
    const rel = relative(entry.dir, dir);
    if (!rel || rel.startsWith('..')) return [];
    try {
      return readdirSync(dir, { withFileTypes: true })
        .filter((d) => d.isFile() && !d.name.startsWith('.'))
        .map((d) => `${folder}/${d.name}`)
        .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
    } catch {
      return [];
    }
  }

  /** A text file of the save, cut to max characters. */
  text(entry: Entry, path: string | undefined, max: number): { text: string; cut: boolean } | null {
    const full = this.file(entry, path);
    if (!full) return null;
    try {
      const text = readFileSync(full, 'utf8');
      return text.length > max ? { text: text.slice(0, max), cut: true } : { text, cut: false };
    } catch {
      return null;
    }
  }
}
