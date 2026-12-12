// The build's id, which tells the popup that Chrome runs an older background.

import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { buildId } from '../../scripts/build-id.mjs';

describe('buildId', () => {
  let root: string;
  const write = (path: string, text: string) => writeFileSync(join(root, path), text);
  const id = () => buildId(root, ['src', 'manifest.json']);

  beforeEach(() => {
    root = mkdtempSync(join(tmpdir(), 'cv-build-id-'));
    mkdirSync(join(root, 'src/popup'), { recursive: true });
    write('src/index.ts', 'one');
    write('src/popup/main.ts', 'two');
    write('manifest.json', '{}');
  });
  afterEach(() => rmSync(root, { recursive: true, force: true }));

  it('is the same for the same source, and ignores files that are not source', () => {
    const first = id();
    expect(first).toMatch(/^[0-9a-f]{16}$/);
    write('src/.DS_Store', 'Finder');
    expect(id()).toBe(first);
  });

  it('changes with a file, its name, and the manifest', () => {
    const seen = new Set([id()]);
    write('src/popup/main.ts', 'two, edited');
    seen.add(id());
    write('src/popup/new.ts', '');
    seen.add(id());
    write('manifest.json', '{"version":"2"}');
    seen.add(id());
    expect(seen.size).toBe(4);
  });

  it('covers the real source', () => {
    expect(buildId()).toMatch(/^[0-9a-f]{16}$/);
  });
});
