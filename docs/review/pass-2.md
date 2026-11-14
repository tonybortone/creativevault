# Review, pass 2: the code

Reviewed the three build branches at the pinned commits, each against `main` (`4438c36`), `docs/spec.md`, `schema/save.schema.json`, `CLAUDE.md` and the native messaging contract in `docs/messaging.md` (branch `structure-ci`, which keeps the original contract: ping, listSpaces, save, errors `no_space`, `too_big`, `write_failed`, `trial_ended`).

| Branch | Commit | Build | Tests |
| --- | --- | --- | --- |
| `feat/extension` | `63c7e12` | `npm run build` passes (typecheck plus two Vite builds) | 101 unit tests pass, 19 Playwright tests pass (against the mock host) |
| `feat/mac-app` | `1142041` | `swift build` passes | 60 tests in 11 suites pass |
| `feat/landing` | `8d5af90` | typecheck, lint and `next build` pass | 5 tests pass |

Method: the `code-review-checklist` and `code-architecture` skills; contract and cross branch checks by hand, including running the built `creativevault-host` against a temporary library and support folder (`CREATIVEVAULT_LIBRARY`, `CREATIVEVAULT_SUPPORT_DIR`) to confirm X2, X3, X4, X5 and X10, and a Node plus Swift test for X7; focused passes by `github-pr-reviewer` (extension, Mac app) and `accessibility-auditor` (all three UIs). Findings were checked against the code before they went in. Paths are relative to the repository root; line numbers are at the pinned commits.

Severity: **Critical** breaks the product for a normal user or writes outside the library. **High** loses or duplicates data, breaks the contract, or lets the trial be bypassed. **Medium** is wrong in a common edge case. **Low** is polish.

What is good: both sides agree on the host name, the extension id (the manifest `key` gives `mlpepodlbdlfobmbcnfmamochhhnohgg`, the same id the Mac scripts allow), the framing, the four error codes and the `files` keys. The Mac host stages every save in a temporary folder and moves it into place in one step, refuses unsafe `space` names, counts the licence under a file lock, and never seeds sample content. The extension hides its own UI before screenshots, stitches tall parts, and starts with an empty library.

## Top findings

| ID | Finding | Severity | Owner |
| --- | --- | --- | --- |
| X1 | The app never installs the Chrome host manifest, so a normal install can never connect | Critical | mac |
| X2 | A retried save is written twice and counted twice | High | mac, extension |
| X3 | The extension's tests run against a mock host that behaves differently from the Swift host | High | extension, mac |
| X4 | Editing a save in the app drops fields it does not know | High | mac |
| X5 | The trial is unlocked by any key in a plain file | High | mac |
| A1 | The Save to search field shows no focus | High | extension |
| A2 | The shortcut ⌥ C types a cedilla | High | extension |

32 findings in all: 1 Critical, 6 High, 17 Medium, 8 Low. By owner, counting shared ones for each side: mac 17, extension 16, landing 4.

Empty first launch: passes on both sides. The Mac app creates nothing until setup, setup only suggests "Inspiration" as a name the user confirms, and the sample library lives in `Tests/` with `exclude: ["Fixtures"]`, never in the app bundle. The extension has a test (`test/unit/noSampleContent.test.ts`) that fails on demo spaces or saves in `src`.

## Cross branch: contract and integration

### X1. The app never installs the Chrome host manifest
- Severity: Critical
- Owner: mac
- Where: `apps/mac/Sources/CreativeVault/Setup/SetupView.swift:126` to `:166`; `apps/mac/scripts/install-host.sh:7`; `apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift` (only called from `Sources/CreativeVaultHost/main.swift:38` and a test)
- Why: Chrome finds the host only through `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.designcheer.creativevault.json`, and nothing in the app writes it; only the developer script does. A user who installs the app and the extension sees "CreativeVault app not found" in Chrome, and the setup step shows "Waiting for the extension…" forever, because the ping that writes `extension.json` can never arrive.
- Fix: on every launch, and again in the setup Chrome step, the app calls `HostManifest(executable: Bundle.main.url(forAuxiliaryExecutable: "creativevault-host")!, extensionIDs: [storeID] + (debug ? [devID] : [])).install()`, shows an error if it throws, and rewrites the file when the app has moved. `scripts/make-app.sh` already puts the host in `Contents/MacOS`. Add a test that the app's launch path writes the manifest into a temporary home.

### X2. A retried save is written twice and counted twice
- Severity: High
- Owner: mac, extension
- Where: `apps/extension/src/background/native.ts:24` (60 s save timeout), `apps/extension/src/content/controller.ts:403` to `:409` (Try again sends the same `built` save); `apps/mac/Sources/CreativeVaultCore/NativeMessaging/NativeHost.swift:142`, `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:287` and `:454` (`uniqueURL` adds `-2`)
- Why: when a big save takes longer than 60 s (a slow disk, iCloud, a large screenshot), the extension reports "The app did not answer" while the host keeps writing. The user presses Try again, the host writes a second folder with the same `id` under a `-2` name, and the trial counts two saves. Two save.json files with one id then confuse search and the save detail view. Confirmed on the built host: the same request twice gave `…-01JD8Z6Q4M3T9V2B7K5N1R8C0F` and `…-01JD8Z6Q4M3T9V2B7K5N1R8C0F-2`, and `savesMade` went to 2.
- Fix: the host treats `id` as an idempotency key: before writing, it looks for an existing save with that id in the target space (a small id to folder map in the snapshot, or a scan of folder names, which end in the id) and, if found, replies `ok` with the existing `path` without writing or counting. Add a test that sends the same save twice and expects one folder and one counted save. Keep the extension behaviour of resending the same id.

### X3. The extension's tests run against a host that behaves differently
- Severity: High
- Owner: extension, mac
- Where: `apps/extension/test/mock-host/library.mjs:52`, `:160`, `:186`, `:188` against `apps/mac/Sources/CreativeVaultCore/NativeMessaging/NativeHost.swift:65`, `:93` and `apps/mac/Sources/CreativeVaultCore/Services/FolderNames.swift:39`, `Licence.swift:53`
- Why: all 19 Playwright tests pass, but against a mock that differs from the real host in four ways. The mock's ping adds `freeSavesLeft`, the Swift ping does not (the built host answers exactly `{"ok":true,"version":"1"}`), so the popup's "20 free saves" and "1 free save" states (tested in `test/e2e/popup.spec.ts:80` and `:110`) never appear with the real app. The mock counts the saves in the library, the Swift host counts saves ever made on this Mac. The mock returns `too_big` above 4 MB per text file, the Swift host above 50 MB in total. The mock names folders with the last 10 characters of the id in lowercase, the Swift host with the whole id in uppercase.
- Fix: decide `freeSavesLeft` in `docs/messaging.md` (recommended: add it as an optional ping field) and return `LicenceStatus.freeSavesLeft`, which already exists, from `NativeHost.ping()`. Run the Playwright suite a second time against the real Swift host: build `creativevault-host`, point the test manifest at it, and set `CREATIVEVAULT_LIBRARY` and `CREATIVEVAULT_SUPPORT_DIR` (both exist) to temporary folders, so the test never touches the user's real licence file. Make the mock follow the Swift rules for counting, limits and folder names, or drop the rules it cannot follow.

### X4. Editing a save drops fields the app does not know
- Severity: High
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Models/Save.swift:164` to `:209`; `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:301` (`update`), `:313` (`move`), `:326` (`duplicate`); `apps/mac/Sources/CreativeVaultCore/Models/SaveKind.swift:4`
- Why: `Save` decodes a fixed list of keys and `update`, `move` and `duplicate` rewrite save.json from the struct, so starring or renaming a save written by a newer app on another Mac (the library is in iCloud by default) silently deletes its newer fields. A save with a `kind` the app does not know fails to decode and disappears into `problems`. The host also accepts fields the schema forbids and drops them without saying so: a save with `"futureField": true` got `ok: true` and the field was not in the written save.json.
- Fix: keep the decoded JSON object next to the struct (`[String: Any]` or a `JSONValue` enum) and merge the known fields into it on write. Decode an unknown `kind` as `.unknown(String)` and show it as a plain card. Add a round trip test with an extra field and an unknown kind.

### X5. The trial is unlocked by any key in a plain file
- Severity: High
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Services/Licence.swift:53` to `:56`, `:87`
- Why: `status` returns `.licensed` whenever `licenceKey` is not nil, and the counter lives in `~/Library/Application Support/CreativeVault/licence.json`, so writing `{"savesMade":0}` resets the trial and `{"licenceKey":"x"}` unlocks it. Confirmed on the built host: at `savesMade: 20` it answers `trial_ended`, and with `"licenceKey":"x"` added the same save succeeds. Activation is not built yet (`UnavailableLicenceActivator`), so today nothing better is possible, but this must not ship as is.
- Fix: before v1, `.licensed` requires a verified activation record (the payment provider's response, or a signature from it) stored in the Keychain with `kSecAttrSynchronizable` false, not a bare key in a JSON file. Keep the save counter in the Keychain as well, so deleting the JSON file does not reset it.

### X6. Try again after `no_space` goes back to the space that is gone
- Severity: Medium
- Owner: extension
- Where: `apps/extension/src/content/controller.ts:403` to `:409`; `docs/messaging.md` (errors table)
- Why: the contract says `no_space` shows the Save to picker again with fresh spaces. `deliver` offers Try again with the same `built.save.space`, so it fails the same way every time until the user cancels and starts over.
- Fix: on `no_space`, open the picker with a fresh `listSpaces`, set the chosen folder on the same save (keep its `id`) and send it again.

### X7. A long emoji title makes the host reject the whole save
- Severity: Medium
- Owner: extension
- Where: `packages/core/src/save.ts:46` to `:53` (`cleanTitle`), `apps/mac/Sources/CreativeVaultCore/NativeMessaging/NativeHost.swift:76`
- Why: `cleanTitle` cuts at 199 UTF 16 code units, which can split an emoji in half. `JSON.stringify` then writes a lone `\ud83d`, which Foundation's `JSONSerialization` refuses (confirmed by running both), so the host replies `bad_request` "The message is not a JSON object" and the extension shows "Something went wrong" with a Try again that can never work.
- Fix: cut by code points or graphemes (`Array.from(t)` or `Intl.Segmenter`), never in the middle of a surrogate pair. Add a unit test with 150 emoji. On the host side, map `bad_request` to a clear message in `describeHostError`.

### X8. Chrome error strings map to the wrong advice
- Severity: Low
- Owner: extension
- Where: `apps/extension/src/background/native.ts:29` to `:38`
- Why: `docs/messaging.md` maps "Error when communicating with the native messaging host." to "Save a smaller part" and "Access ... is forbidden." to "Reinstall from the Mac app setup". The code maps the first to "The app did not answer" and the second to "CreativeVault app not found".
- Fix: map each of the four strings to its own code (`too_big` for the communication error, a new `not_allowed` for forbidden) and give each the text from the table.

### X9. Before setup, Chrome says "That space is gone"
- Severity: Medium
- Owner: mac, extension
- Where: `apps/mac/Sources/CreativeVaultCore/NativeMessaging/NativeHost.swift:97`, `:121`; `packages/core/src/messages.ts:127`; `apps/extension/src/content/controller.ts:303`
- Why: when no library is chosen yet, the host answers `listSpaces` and `save` with `no_space` "No library yet", and the extension shows "That space is gone. Pick another space, or create it again in the app." to someone who has never made a space. The picker also keeps its first list of spaces for the life of the page, so a space created in the app meanwhile does not appear.
- Fix: add `library_missing` to `docs/messaging.md` for "no library chosen or the folder is missing" (the contract's open point for `bad_request` can go in the same change), return it from both places, and show "Finish setup in the CreativeVault app". Reload spaces each time the picker opens; the call is cheap.

### X10. Saves from local files always fail
- Severity: Low
- Owner: extension, mac
- Where: `apps/extension/src/shared/restricted.ts:45` (file pages allowed when file access is on), `packages/core/src/save.ts:36` (`domainOf` returns `""` for `file:` URLs); `apps/mac/Sources/CreativeVaultCore/Models/Save.swift:242`
- Why: the schema allows an empty `domain`, the Swift validator does not, so every save from a local HTML file comes back as `bad_request` ("The save has no source domain.", confirmed on the built host) and the user sees "Something went wrong".
- Fix: the extension sets `domain` to `"Local file"` for `file:` URLs (the app already uses "This Mac" for imports, pick one), and the schema gets `"minLength": 1` on `domain` so both sides agree.

## Mac app

### M1. A save that is still syncing shows up as a folder
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:134` to `:150`, `:438`
- Why: any folder inside a space without a `save.json` is treated as a sub folder of the space. iCloud delivers the files of a new save in any order, and older macOS versions show evicted files as `.save.json.icloud`, so on the second Mac a fresh save appears in the sidebar as a folder named `2026-11-13-linear-hero-01M7…` with no saves until save.json lands.
- Fix: a folder whose name matches the save folder pattern (`^\d{4}-\d{2}-\d{2}-.+-[0-9A-Za-z]{10,26}$`) or that holds `.save.json.icloud` is a pending save: show a Downloading placeholder card and call `startDownloadingUbiquitousItem`, never list it as a folder.

### M2. Every change reads the code of every save again
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVault/App/AppModel.swift:228` to `:246`, `apps/mac/Sources/CreativeVaultCore/Services/FolderWatcher.swift:88`
- Why: each FSEvents burst runs `store.load()` and reads up to 128 KB of HTML and CSS for every save to rebuild the search index. With 1,000 saves that is about 128 MB read per change, and with iCloud Optimise Mac Storage it downloads every evicted file of the library just to index it.
- Fix: keep the index keyed by save folder and its modification date, and only reread folders whose paths appear in the event list (FSEvents already passes them); fall back to a full scan only on `kFSEventStreamEventFlagMustScanSubDirs`. Skip files that are not downloaded (`ubiquitousItemDownloadingStatus`) until they are.

### M3. Duplicate skips the trial
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVault/App/AppModel.swift:394` to `:401`
- Why: every other write path in the app (`importFiles`, `addPost`) and the host check the licence and count the save through `performSave`. `duplicate` does neither, so after the trial ends a user can still add saves by duplicating, and the library grows past what the trial rule says. No test reaches `AppModel`, which is why it slipped through.
- Fix: guard with `licence.status.canSave` (show `.trialEnded`) and wrap the call in `licenceStore.performSave { try store.duplicate(item) }`, or decide that copies do not count and write that rule in `docs/spec.md` section 7. Either way, add a test.

### M4. An import that reads nothing still uses a free save
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVault/App/AppModel.swift:627`, `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:373`
- Why: when a file has a known extension but cannot be read (an iCloud file that is not downloaded while offline, no permission), `store.importFiles` puts it in `skipped` and returns without throwing, and `performSave` counts a save anyway. A user can lose free saves without getting anything.
- Fix: count only what was written: inside `performSave`, throw when `result.saved` is empty, or call `recordSave()` once per saved item instead.

### M5. A symlink inside a save folder can make the app read outside it
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Models/SavedItem.swift:28` to `:33`
- Why: `fileURL` rejects absolute paths and `..`, but not symlinks. A save folder synced from another Mac or a shared folder can hold `code/index.html` as a link to any file, which the search index reads (64 KB) and Copy for AI puts on the clipboard (512 KB), on its way to an AI app.
- Fix: resolve the final URL with `resolvingSymlinksInPath()` and check it still starts with the resolved save folder path; otherwise treat the file as missing. Also refuse symlinked space and save folders in `directories(in:)`.

### M6. Duplicate and the licence count are not atomic
- Severity: Low
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:326` to `:336`, `apps/mac/Sources/CreativeVaultCore/Services/Licence.swift:122` to `:126`
- Why: `duplicate` copies the folder into place and then rewrites save.json, so a failure in between leaves a copy with the original id (two folders, one id). `performSave` writes the save before it writes the new count, so if `licence.json` cannot be written the save stays and is not counted.
- Fix: stage the copy like `write` does and move it into place last. In `performSave`, move the new save to the Trash if the count cannot be written.

### M7. Staging folders are left behind and synced
- Severity: Low
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:101` to `:107`, `:234`
- Why: staging lives in `.creativevault/tmp` inside the library, so iCloud uploads every half written save, and a crash or a killed host leaves its staging folder there forever.
- Fix: stage in `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: root, create: true)`, which is on the same volume but outside the synced folder, and have `prepare()` remove staging folders older than a day.

### M8. Imported files: no size limit, and the full path is saved
- Severity: Low
- Owner: mac
- Where: `apps/mac/Sources/CreativeVaultCore/Services/LibraryStore.swift:373`, `:384`
- Why: `Data(contentsOf:)` loads a dropped video of several gigabytes into memory at once. `source.url` stores `file:///Users/<name>/…`, which Copy for AI then hands to AI apps.
- Fix: refuse files over a limit (for example 500 MB) with a clear message, copy with `FileManager.copyItem` instead of reading into memory, and store only the file name with `domain` "This Mac".

## Extension

The capture pipeline is in good shape: the crop scale comes from the captured bitmap divided by the viewport width (right for Retina and page zoom), captures are spaced for Chrome's rate limit, the stitched canvas is capped at 16,000 px, and the HTML cleaner drops scripts, event handlers, `nonce`, `integrity`, `srcdoc`, input and textarea values, and uses `currentSrc` for lazy images.

### E1. A fixed header covers the top of every tall capture
- Severity: Medium
- Owner: extension
- Where: `apps/extension/src/content/screenshot.ts:76` to `:99`
- Why: for a part taller than the window, the first slice scrolls the part's top to the top of the window, where a fixed or sticky site header sits, and only hides floating elements after that first slice. Every stitched screenshot of a page with a fixed nav shows the nav over the top of the saved part. The single screen path never hides them at all.
- Fix: call `floatingElements(el)` and hide them before the first `shot:part` and before `shot:single`, restoring them in the existing `finally`. Add an e2e fixture with a fixed header over a tall section.

### E2. The page's hover state is captured
- Severity: Medium
- Owner: extension
- Where: `apps/extension/src/content/ui/overlay.ts:24` (`pointer-events: none`), `apps/extension/src/content/screenshot.ts:55`
- Why: the overlay lets the pointer through, so the element under the cursor is in its `:hover` state when the user clicks. The screenshot, the computed CSS and the colours then record the hover look as the resting style (raised in pass 1, still open).
- Fix: while picking, cover the page with a transparent shield that takes the pointer, and find the target with `document.elementsFromPoint`, skipping the shield; then the page never sees hover. For hover animation saves, read the resting and hover states on purpose instead of by accident.

### E3. URLs and data attributes can carry secrets
- Severity: Medium
- Owner: extension
- Where: `apps/extension/src/content/saves.ts:24` (`location.href`), `apps/extension/src/content/extract/html.ts:48` to `:76`
- Why: the page URL is saved with its full query and fragment, so magic links, `?token=`, signed CDN URLs and OAuth `#access_token=` go into save.json and on to AI apps through Copy for AI. Every `data-*` attribute is kept verbatim, so values such as `data-csrf` or `data-user-id` land in `code/index.html`.
- Fix: before saving, drop the fragment and any query parameter whose name looks secret or signed (`token`, `key`, `sig`, `signature`, `auth`, `code`, `session`, `jwt`, `expires`, `x-amz-*`, `x-goog-*`), from `source.url` and from URLs inside the HTML and CSS. Empty `data-*` values that look like a JWT, an email or a long random string. Add unit tests for both.

### E4. The protocol version from ping is never checked
- Severity: Medium
- Owner: extension
- Where: `packages/core/src/messages.ts:16`, `apps/extension/src/popup/main.ts:62` to `:66`
- Why: `docs/messaging.md` says the extension compares the version from `ping` and asks the user to update the older side. `PROTOCOL_VERSION` is defined but never compared, so after a protocol change the popup says Ready and saves fail later.
- Fix: in `popupState`, compare `ping.version` with `PROTOCOL_VERSION` and show "Update CreativeVault" or "Update the extension" before picking. Add a unit test for a `"2"` reply.

### E5. Small issues
- Severity: Low
- Owner: extension
- Where and fix:
  - `apps/extension/src/content/screenshot.ts:88`: when a `shot:part` fails, `shot:end` is never sent, so the large canvas stays in the service worker's `sessions` map; send `shot:end` in `finally`.
  - `apps/extension/src/content/controller.ts:224`: Esc does nothing while the error card of a failed save is shown (`state` stays `saving`); handle Esc there too.
  - `packages/core/src/save.ts:142`: `isUri` accepts `javascript:` while the schema's `uri` format does not; allow only `http:`, `https:` and `file:`, and add the case to `schema.test.ts`.

## Landing

### G1. The FAQ promises version 1.1 features
- Severity: Medium
- Owner: landing
- Where: `apps/landing/lib/faq.ts:15`, `:31`; `docs/scope.md:35`, `:36`
- Why: "Claude, ChatGPT, Gemini and Cursor can also connect to your library once and open your saves by themselves" describes the MCP server, and "some animations driven by scripts save as a recording only" describes motion recording. Both are version 1.1, so at launch the page promises what the app cannot do.
- Fix: for 1.0 say "Paste any save into any AI chat with Copy for AI, code included. Connecting AI apps to your library directly comes in version 1.1." and drop the recording sentence until 1.1, or mark both as "Coming in 1.1".

### G2. Download and Add to Chrome go nowhere yet
- Severity: Low
- Owner: landing
- Where: `apps/landing/lib/site.ts:21`, `:22`
- Why: both links point to `#pricing`. Fine before launch, but nothing fails the build if they are still placeholders on launch day.
- Fix: add a test that fails a production build (`NEXT_PUBLIC_SITE_URL` set) while either link starts with `#`.

## Accessibility

Checked against the `CLAUDE.md` rules and WCAG 2.2 AA. No text under 12 px was found: the 10 and 11 point sizes in the Mac app are icons.

### A1. The Save to search field shows no focus
- Severity: High
- Owner: extension
- Where: `apps/extension/src/content/ui/styles.ts:101` (`.cv-search input { outline: 0 }`), `:17` (the global `input:focus-visible` rule)
- Why: both selectors have the same specificity and the `.cv-search input` rule comes later, so it removes the focus outline, and the field's border does not change on focus. A keyboard user cannot see where focus is (WCAG 2.4.7, `CLAUDE.md` keyboard rule).
- Fix: drop `outline: 0` from `.cv-search input` and add `.cv-search:focus-within { box-shadow: 0 0 0 2px var(--cv-accent-blue-solid); }`, with a neutral border when not focused.

### A2. The shortcut ⌥ C types a cedilla
- Severity: High
- Owner: extension
- Where: `apps/extension/public/manifest.json` (`commands.start-picker.suggested_key`)
- Why: on US, Italian, French, German, Spanish and Portuguese Mac layouts Option C types ç, so the shortcut either steals that character in every text field or does not fire. Raised in pass 1, still open. The app's toast also tells users to press ⌥ C (`apps/mac/Sources/CreativeVault/App/AppModel.swift:688`).
- Fix: `"mac": "MacCtrl+Shift+C"` (⌃ ⇧ C). Show the real key in the popup and the app from `chrome.commands.getAll`, not a hard coded ⌥ C.

### A3. The Found panel is a dialog that does not hold focus
- Severity: Medium
- Owner: extension
- Where: `apps/extension/src/content/ui/foundPanel.ts:104`
- Why: it has `role="dialog"` but no `aria-modal` and no Tab trap, so Tab leaves into the page and VoiceOver reads the page behind it (WCAG 2.4.3, 4.1.2). `howItWorks.ts:53` already does it right.
- Fix: add `'aria-modal': 'true'` and the same Tab and Shift Tab loop as `howItWorks.ts`, and return focus to where it was on close.

### A4. Toasts in the Mac app are not announced
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVault/App/RootView.swift:244`
- Why: `ToastView` marks itself as static text, which VoiceOver only reads when the user moves to it, so "Saved to Inspiration" or an error is never heard (WCAG 4.1.3).
- Fix: when a toast is added, post `AccessibilityNotification.Announcement(toast.message).post()` (macOS 14).

### A5. Quiet buttons change on hover but not on focus
- Severity: Medium
- Owner: mac
- Where: `apps/mac/Sources/CreativeVault/Shared/Components/Buttons.swift:52`
- Why: the `quiet` pill style changes colour and background only while hovering, which breaks the `CLAUDE.md` rule "hover actions also on focus".
- Fix: read `@Environment(\.isFocused)` in `PillButtonBody` and use `hovering || isFocused` for both values.

### A6. The Your AI tabs advance with no pause button
- Severity: Medium
- Owner: landing
- Where: `apps/landing/components/sections/your-ai.tsx:49`
- Why: the tabs move on every 6 seconds and only pause on hover or focus inside, so there is no visible way to stop them (WCAG 2.2.2).
- Fix: a Pause and Play button next to the tab list, with `aria-label` "Pause" or "Play", feeding the same `running` flag. Start paused under `prefers-reduced-motion`.

### A7. Small issues
- Severity: Low
- Owner: extension, landing
- Where and fix:
  - `apps/extension/src/content/ui/styles.ts:107`: `.cv-clear` is 20 by 20 px; make the hit area 24 px with padding (WCAG 2.5.8).
  - `apps/extension/src/content/ui/spacePicker.ts:25`: the field's only visible label is its placeholder; add a visible or visually hidden `<label>` tied to it (WCAG 3.3.2).
  - `apps/landing/components/sections/questions.tsx:67`: each answer has `role="region"`, which floods the landmark list; remove it.
  - `apps/landing/app/globals.css:327`: the sources marquee pauses only on hover and focus; mark it `aria-hidden="true"` if it is decorative, or add a pause button (WCAG 2.2.2).

## Suggested order

1. Mac app: X1 (install the host manifest), then X2 (one folder per id), X5 (verified licence), X4 (keep unknown fields), M3 and M4 (trial counting).
2. Extension: A2 (shortcut), A1 (focus), X6 (retry after `no_space`), X7 (emoji titles), E1 to E4.
3. Both, in `docs/messaging.md` first: `freeSavesLeft` in ping and `library_missing` (X3, X9), then run the Playwright suite against the real host.
4. Landing: G1 before launch, A6.

Pass 1 items still open in the code: the hover shield (E2), the shortcut (A2), unknown fields (X4), secrets in URLs (E3), the staging and cache folder inside iCloud (M7), and the contract proposals in `docs/reviews/logic-review.md` (B3, B4), which `docs/messaging.md` has not taken up yet.
