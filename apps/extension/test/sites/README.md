# Runs on real pages

These scripts drive the extension in real Google Chrome on real websites, against a built host. They are not part of `npm test`: they need the network, Google Chrome and a host. Each starts Chrome through one launcher, [`launch.mjs`](launch.mjs), which the landing's capture scripts (`apps/landing/capture`) use too.

| Script | Command | What it does |
| --- | --- | --- |
| [`run.mjs`](run.mjs) | `CV_REAL_HOST=<host> SITES_OUT=<folder> npm run test:sites` | The whole flow on nine real pages: every kind of save, checked against the schema, with a copy of each preview and site icon |
| [`accuracy.mjs`](accuracy.mjs) | `CV_REAL_HOST=<debug host> ACCURACY_OUT=<folder> npm run test:accuracy` | Proves each save is the element that was picked, on 18 targets |
| [`host-errors.mjs`](host-errors.mjs) | `CV_REAL_HOST=<debug host> HOST_ERRORS_OUT=<folder> npm run test:host-errors` | What the user sees for each way Chrome can fail to reach the app |
| [`shots.mjs`](shots.mjs) | `CV_REAL_HOST=<host> SHOTS_OUT=<folder> SHOTS_LABEL=<label> npm run test:shots` | JPEG screenshots of every state of the UI, in light and dark |
| [`function-check.mjs`](function-check.mjs) | `CV_REAL_HOST=<debug host> CHECK_OUT=<folder> [CHECK_SHOTS=<folder>] [CHECK_ONLY=id,id] npm run test:functions` | Every function a person can use, one check each with a screenshot: how picking starts, every kind of save, selections and code, tall parts at 100 and 125 %, Save to, the receipt, saving with no limit, and hard pages (closed shadow root, iframes, a strict CSP, the Web Store). Open on the receipt runs on the mock host, as the real one would start the installed app |
| [`notion-hero.mjs`](notion-hero.mjs) | `CV_REAL_HOST=<debug host> NOTION_SHOTS=<folder> npm run test:notion` | Saves the hero of notion.com (headline, the line under it, the buttons and the picture) and checks the save against a CDP screenshot of the same box. The library stays in `<temporary folder>/cv-notion-test` for the app to open |

`accuracy.mjs`, `host-errors.mjs` and `notion-hero.mjs` go through [`harness.mjs`](harness.mjs), which adds one space and the helpers that drive the popup, Save to and the save card. [`measure.mjs`](measure.mjs) holds what `accuracy.mjs` and `notion-hero.mjs` measure: the element meant, the pointer spot and ↑ presses, the picker's outline, crops and picture likeness. The `CREATIVEVAULT_*` overrides only work in a debug host, so use `apps/mac/.build/debug/creativevault-host`. `CHROME_PATH` picks another Chrome.

## The launcher

```js
import { launchChrome } from './launch.mjs';

const chrome = await launchChrome({ library, support, host, build: 'test', headless: true });
// chrome: { browser, context, worker, id, version, pid, profile, extension, build, endpoint, close }
await chrome.close();
```

| Option | Default | Meaning |
| --- | --- | --- |
| `library`, `support` | required | The folders the host gets as `CREATIVEVAULT_LIBRARY` and `CREATIVEVAULT_SUPPORT_DIR` |
| `host` | the mock host | The host executable |
| `build` | `test` | `test` loads `dist-test` (`npm run build:test`: an open shadow root and the popup's `?tab=` hook) and adds `tabs` and `<all_urls>`, because a script cannot grant `activeTab`. `release` loads `dist` (`npm run build`) exactly as it ships, with no manifest edits: `activeTab` comes from a real click on the toolbar button or a real press of the shortcut, so it suits a headed run |
| `headless` | `true` | `false` opens a real window |
| `profile` | a new temporary folder | The `--user-data-dir`. One made by the launcher is deleted by `close()`; one passed in is left for its owner |
| `size` | `[1440, 900]` | The window size |
| `scale` | `2` headless, the display's own headed | `--force-device-scale-factor` |
| `hostSetup` | none | `(dir, { library, support })` writes the host manifest itself, for runs where the app must not be reachable |
| `otherCopy` | `false` | Loads a copy without the manifest key, so it gets another id |
| `firstRun` | `false` | Keeps the first run state instead of marking it done |
| `consent` | `true` | Agrees to the consent screen up front. `false` keeps the screen, so nothing is captured until someone chooses Agree |
| `url` | `about:blank` | The first tab |

Chrome 137 and later no longer load an unpacked extension from the command line, so Chrome starts with `--enable-unsafe-extension-debugging` and the launcher loads a copy of the build over CDP (`Extensions.loadUnpacked`). The copy sits in its own temporary folder, so a rebuild during a run changes nothing. The host manifest goes into the profile's own `NativeMessagingHosts` folder, where Chrome looks for it when it starts with `--user-data-dir`.

Chrome starts with `--remote-debugging-port=0`: it picks a free port and writes it to `DevToolsActivePort` in the profile, and the launcher connects to exactly that endpoint (`endpoint`), so it never attaches to another browser and several runs can start at once. If Chrome cannot start or exits before it is ready, the launcher stops at once. Whatever happens, a failed start removes the folders the launcher made.

## Folders

- The profile must be inside the system temporary folder (`os.tmpdir()` or `/tmp`, resolved). The launcher stops otherwise.
- The profile, the library and the support folder must not be or hold any real folder: `~/Library/Application Support/Google` (every Chrome profile and the user level `NativeMessagingHosts`), `~/Library/Application Support/Chromium`, `~/Library/Application Support/CreativeVault`, `~/Library/Mobile Documents` and `~/CreativeVault`. The launcher stops otherwise.
- The host gets exactly the library and support folder passed in. Chrome starts without the caller's `CREATIVEVAULT_*`, `CV_MOCK_LIBRARY` and `CV_MOCK_SUPPORT_DIR` (the host inherits Chrome's environment), and the host manifest's launcher sets the two folders as fixed values. So a run started from a shell that exports another library, such as the landing's `capture/env.sh`, still writes only where it was told.
- So nothing here reads or writes the user's own Chrome profile, the real `NativeMessagingHosts` folder or the real library.
- `run.mjs`, `accuracy.mjs` and `host-errors.mjs` keep their library and report in the folder you name; the profile goes at the end. `shots.mjs` keeps only the screenshots.
- Run one Chrome at a time, and check `df -h /` first: a run needs about 1 GB.
