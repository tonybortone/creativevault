# Native messaging contract

How the Chrome extension and the Mac app talk. This file is the single source: the extension (`apps/extension`) and the Mac app (`apps/mac`) both follow it. Change it here first, in the same pull request as the code on both sides.

Contract version: `1`.

## Transport

| What | Value |
| --- | --- |
| Host name | `com.designcheer.creativevault` |
| Protocol | Chrome native messaging over stdio |
| Framing | Each message is UTF 8 JSON, preceded by its length in bytes as a 32 bit unsigned integer in native byte order (little endian on every Mac Chrome supports) |
| One request, one reply | The extension sends one request and waits for exactly one reply |
| Size, extension to app | Chrome refuses messages over 64 MiB. The app may reply `too_big` for smaller ones it will not accept. Here 1 MB is 1 000 000 bytes: 50 MB of files is about 66.7 MB as base64, just under the 64 MiB (67.1 MB) limit |
| Size, app to extension | At most 1 MB. Replies are small, never send file contents back |

The extension calls `chrome.runtime.sendNativeMessage("com.designcheer.creativevault", request)`. Chrome starts the host, passes the request, reads the reply, and the host exits.

### Host manifest

The Mac app writes the host manifest each time it opens and again in setup. Chrome's copy is always written, at:

```
~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.designcheer.creativevault.json
```

The same file goes into `NativeMessagingHosts` in the folder of the browser you capture in, even before it has run once, and in the folder of every other Chromium browser the app knows whose folder exists (a folder can outlive its browser, so this writes a few files no browser reads). `ChromiumBrowser.all` in the app lists each browser with its folder and where it reads the file, and the README's uninstall steps list them all.

- Chrome, its test builds, Chromium and every Edge build read only their own folder.
- Every Brave build, Opera and Arc read only Chrome's. Their own folder is written too, in case that changes.
- Every Vivaldi build reads the first file it finds, in its own folder, then in Chrome's, so a file left in its own folder wins, even an old one.
- For Dia, Opera GX and Opera Developer it is not known for sure, so both folders count.

A folder that can't be written doesn't stop the others. After writing, the app reads the files in the capture browser's own folder and in Chrome's, and shows an error, naming that browser, only when it may then miss the host: no file that starts this app's host and lets in the extension where that browser reads. Each file it writes is made readable (mode 644), because a file that is replaced keeps its old mode.

When an administrator turns off the `NativeMessagingUserLevelHosts` policy, Chrome and Edge read only the folders for the whole Mac (`/Library/Google/Chrome/NativeMessagingHosts`, `/Library/Microsoft/Edge/NativeMessagingHosts`), which the app does not write, so the extension can't reach it there.

```json
{
  "name": "com.designcheer.creativevault",
  "description": "CreativeVault: saves what you capture in your browser to your library folder.",
  "path": "/Applications/CreativeVault.app/Contents/MacOS/<host executable>",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://<extension id>/"]
}
```

`path` must be absolute. `allowed_origins` lists every extension id the app lets in: the unpacked copy's, fixed by the `key` in the extension manifest, and the Chrome Web Store copy's once that item exists (`HostInstaller.extensionIDs` in the app, `EXTENSION_IDS` in `packages/core`). See [`chrome-web-store.md`](chrome-web-store.md).

## Requests and replies

Every request has a `type`. Every reply has `ok`.

### ping

Checks that the app is installed and which contract version it speaks, and tells the app the extension is there. The extension pings when it is installed or updated, when Chrome starts, and before its first save, so setup sees the extension without a click on its icon.

```json
{ "type": "ping", "shortcut": "⌃⇧C" }
```

`shortcut` is optional: the picker shortcut set in Chrome, as Chrome shows it. The app keeps it in its `extension.json` with the time it last heard from the extension, and shows it in setup and Settings.

| `shortcut` in the ping | The app |
| --- | --- |
| A shortcut, such as `"⌃⇧C"` | Keeps it |
| `""` (empty) | Forgets the one it knew: no shortcut is set in Chrome. The extension sends this when the user removes the shortcut |
| Left out | Keeps the one it knew. An older extension, or a ping that does not read the shortcut |

The app ignores a shortcut over 32 characters or holding a control character, and keeps the one it knew. That is never an error.

```json
{ "ok": true, "version": "1", "kinds": ["section", "image", "icon", "font", "colours", "link", "page", "motion", "post", "video", "prompt", "code"] }
```

Saving has no limit. An older app may still send `freeSavesLeft`. The extension ignores it.

`kinds` is optional: the save kinds this app writes from a `save` request. An app that leaves it out writes only `section`, `image`, `icon`, `font`, `colours`, `link`, `page`, `motion`, `post` and `video`. The extension never sends a save whose kind the app does not list, and shows Update CreativeVault to save this instead. `board`, `note` and `book` are never listed: boards, notes and books are made in the app.

`ping` always succeeds when the app is installed, even before a library is chosen.

### listSpaces

Lists the spaces for the Save to picker.

```json
{ "type": "listSpaces" }
```

A library with no spaces replies `ok` with an empty `spaces` list. No library replies `library_missing`.

```json
{
  "ok": true,
  "spaces": [
    { "name": "Inspiration", "folder": "inspiration", "colour": "blue", "count": 42 }
  ]
}
```

| Field | Type | Meaning |
| --- | --- | --- |
| `name` | string | Display name, from `space.json` |
| `folder` | string | Folder name under `spaces/`. This is the value to put in `save.space` |
| `colour` | string | Space colour: only one of the nine accent names in `packages/tokens`: `blue`, `green`, `orange`, `pink`, `purple`, `red`, `teal`, `yellow`, `indigo`. An unknown value shows as neutral |
| `count` | integer | Number of saves in the space |

### createSpace

Makes a space, like New space in the app. The extension sends it from the New space row in Save to and in Found on this page.

```json
{ "type": "createSpace", "name": "Moodboard" }
```

```json
{ "ok": true, "created": true, "space": { "name": "Moodboard", "folder": "moodboard", "colour": "pink", "count": 0 } }
```

| Field | Type | Meaning |
| --- | --- | --- |
| `name` (request) | string | The space name the user typed |
| `created` | boolean | `true` when the app made the space, `false` when one with that name already existed |
| `space` | object | The space, with the same fields as one entry of `listSpaces`. Its `folder` goes in `save.space` |

Rules

- `name` is trimmed first. Empty after trimming, over 100 characters (Unicode code points) or holding a control character (U+0000 to U+001F, U+007F) is `bad_request`. The name is checked before the library, so a bad name is `bad_request` even when there is no library.
- A space with the same name, ignoring case, already exists: nothing is made, and the reply is that space with `"created": false`. The same holds when the app makes it at the same moment, so a retry or a race never makes two.
- The folder is the name as a slug: lower case ASCII letters and digits joined by single hyphens, accents folded (`Café Über` becomes `cafe-uber`), at most 48 characters, `space` when nothing is left. `-2`, `-3` and so on are added when the folder is taken.
- The extension never sends a colour. The app gives the first of `blue`, `pink`, `green`, `orange`, `purple`, `teal`, `yellow`, `indigo`, `red` that no space has yet, and starts the order again once all nine are used. So the reply's `colour` is always one of the nine accent names.
- No library folder: `library_missing`. The space could not be written: `write_failed`.

### save

Writes one save to the library.

```json
{
  "type": "save",
  "save": {
    "schemaVersion": 1,
    "id": "01JD8Z6Q4M3T9V2B7K5N1R8C0F",
    "kind": "section",
    "title": "Linear hero",
    "source": { "url": "https://linear.app", "domain": "linear.app", "pageTitle": "Linear" },
    "space": "inspiration",
    "createdAt": "2026-11-13T21:04:00Z"
  },
  "files": {
    "screenshot": "data:image/png;base64,...",
    "preview": "data:image/webp;base64,...",
    "html": "<section class=\"hero\">...</section>",
    "css": ".hero { ... }"
  }
}
```

```json
{ "ok": true, "id": "01JD8Z6Q4M3T9V2B7K5N1R8C0F", "path": "spaces/inspiration/2026-11-13-linear-hero-01JD8" }
```

Rules

- `save` must be valid against [`schema/save.schema.json`](../schema/save.schema.json). The extension creates the `id` (a ULID) and `createdAt`.
- `save.space` is a `folder` from `listSpaces`.
- `source.domain` is never empty. A page opened from a file (`file:` URL) uses `This Mac`, the same text as imports.
- `save.id` is an idempotency key. When a save with the same `id` already exists in the same space, the app replies `ok` with the existing `path` and writes nothing. Retrying a save whose reply was lost never makes a second copy.
- Every entry in `files` is optional. Send only what the kind has: a link save sends none, a section sends the first four, an image save adds `image`, a font save adds `fonts`, a prompt sends `text` and maybe `results` and `favicon`, a code save sends `text` and `favicon`.
- The app writes the files to the names below and fills `save.files` with their relative paths: `files.image` is `image.<ext>`, `files.fonts` lists `fonts/<name>` for each font. When it writes a favicon, it also sets `source.favicon` to that file's relative path:

| `files` key | Written to | Format |
| --- | --- | --- |
| `screenshot` | `screenshot.png` | PNG data URL |
| `preview` | `preview.webp` | WebP data URL of the element alone: cropped tightly to its border box plus its shadow, centred, captured at the device pixel ratio (2x minimum), up to 2400 px on the long side. A part taller than the window is one full size capture by Chrome, stitched only when DevTools or another client is on the tab, or Chrome refuses its debugger |
| `html` | `code/index.html` | Plain text |
| `css` | `code/styles.css` | Plain text |
| `image` | `image.<ext>` | Data URL of the original image bytes, as the page serves them, up to 20 MB. Any web image type; the extension follows the type: `png`, `jpg` (`image/jpeg`), `gif`, `webp`, `avif`, `svg` (`image/svg+xml`), `ico` (`image/x-icon`, `image/vnd.microsoft.icon`) |
| `fonts` | `fonts/<name>` | List of `{ "name": "Inter-SemiBold.woff2", "data": "data:font/woff2;base64,..." }`, at most 10 files, each up to 5 MB. Type `font/woff2`, `font/woff`, `font/ttf` or `font/otf`, matching the name |
| `favicon` | `favicon.png` | PNG data URL: the site's best icon, rendered to 128 px |
| `video` | `motion.<ext>` | Video data URL (WebM, MP4 or QuickTime): a Motion save's recording of the part or area, under 20 MB. The extension records MP4 (H.264) where Chrome can, else WebM |
| `text` | `prompt.txt`, `prompt.md` or `code/snippet.<ext>` | Plain text. A prompt goes to `prompt.md` when `save.prompt.format` is `markdown`, else `prompt.txt`, up to 1 MB. Code goes to `code/snippet.<ext>`, the extension from `save.code.language` (table in `packages/core/src/code.ts`, `txt` when unknown), up to 2 MB. CR LF becomes LF |
| `results` | `results/1.<ext>`, `results/2.<ext>` … | List of data URLs, at most 12, in order. Each an image of the `image` types, up to 20 MB |

- `fonts` only holds font files the page itself serves and allows to load: the files it loads through `@font-face`, fetched from the same origin or where CORS allows it. The extension never guesses a font URL, and leaves out a font it cannot fetch.
- A font `name` is a plain file name: unique in the save ignoring case, at most 100 characters, no `/`, `\`, `:` or control character, not starting with `.`, ending in `.woff2`, `.woff`, `.ttf` or `.otf`. Any other name is a `bad_request`, so nothing is ever written outside the save folder.
- An SVG image is written as it is. The app shows it only as an image, never as a document, so a script inside it never runs.
- The limits are on decoded bytes. The extension stays within them. The app replies `too_big` when the image is over 20 MB, a font is over 5 MB, there are more than 10 fonts, or all files together are over 50 MB.
- A `prompt` or `code` save carries `files.text`, not empty. Without it the reply is `bad_request`.
- The app sets `files.text`, `files.results` and `prompt.nextResult`. For a prompt with an image result it also sets `files.preview` to the first image result, without a copy.
- A `board` save is `bad_request` ("Boards are made in the CreativeVault app."). Boards are made in the app.
- A `note` save is `bad_request` ("Notes are written in the CreativeVault app."). The extension never sends one.
- A `book` save is `bad_request` ("Books are added in the CreativeVault app."). The extension never sends one.
- `too_big` also covers: a prompt text over 1 MB, code over 2 MB, a result over 20 MB, more than 12 results.
- `fitFiles` never drops `text`. It drops a result that is not an image data URL of the `image` types or is over 20 MB, and every result past the twelfth. Then, over 50 MB in all, it drops the screenshot first, then the largest results, then the largest fonts, then the original image.

- `path` in the reply is relative to the library folder. The folder name follows `docs/spec.md`, section 1: date, slug, short id.
- The app writes the save completely or not at all. A failed save leaves no folder behind.

### open

Opens one of the app's own links, so the extension needs no Chrome prompt and leaves no empty tab.

```json
{ "type": "open", "url": "creativevault://save/01JD8Z6Q4M3T9V2B7K5N1R8C0F" }
```

```json
{ "ok": true }
```

`url` is exactly one of these links, character for character:

| `url` | Opens |
| --- | --- |
| `creativevault://open` | The library |
| `creativevault://settings` | Settings |
| `creativevault://save/<id>` | That save. `<id>` is its ULID: 26 upper case Crockford base 32 characters, the digits and `A` to `Z` without `I`, `L`, `O` and `U` |

Rules

- Anything else is `bad_request`: another scheme or path, a lower case id, a query or a fragment. Nothing outside the app is ever opened.
- The app hands the link to macOS (`NSWorkspace.open`), which starts CreativeVault when it is not running. It replies `ok` once the link is handed over and does not wait for the save to show.
- macOS does not take the link: `write_failed`.
- When the reply is not `ok`, the extension opens the link through Chrome instead, unless the app is not installed or this is another copy of the extension. An older app replies `bad_request` because it does not know `open`, and gets the same fallback. When the fallback fails too, the extension says "Open CreativeVault on your Mac to see it."

## Errors

Any request can fail with:

```json
{ "ok": false, "error": { "code": "no_space", "message": "The space \"inspiration\" does not exist." } }
```

| Code | When | What the extension shows |
| --- | --- | --- |
| `library_missing` | No library folder is chosen yet, or the chosen folder is missing. Returned by `listSpaces`, `createSpace` and `save` | Open the Mac app to choose the library folder |
| `no_space` | `save.space` is not a space in the library | The Save to picker again, with fresh spaces |
| `too_big` | The decoded files are over 50 MB in total, or one is over its own limit (image 20 MB, font 5 MB, 10 fonts) | Save without the screenshot, or a smaller part |
| `write_failed` | The save or the space could not be written (disk full, no permission), or macOS did not take an `open` link | Try again, open the Mac app |
| `bad_request` | A request the app cannot read (not JSON, no or unknown `type`), a `save` that breaks the schema, a file it cannot take (a font name outside the rules, a data URL of the wrong type), a `createSpace` name outside the rules, or an `open` link that is not one of the three | Something went wrong, try again. This is a bug on one side |

`message` is plain English for logs. The extension shows its own text for each code. An older app may still answer `trial_ended`. The extension shows its general error for it, as for any code it does not know.

Two more codes are decided in the extension, before anything is sent:

| Code | When | What the extension shows |
| --- | --- | --- |
| `kind_unsupported` | The ping has no `kinds`, or they leave out the kind being saved | Update CreativeVault to save this |
| `text_too_long` | The text is over 1 MB (prompt) or 2 MB (code) | This text is too long |

### When the app is not reachable

These come from Chrome, not from the app, as `chrome.runtime.lastError`:

| Chrome message | Meaning | What the extension shows |
| --- | --- | --- |
| `Specified native messaging host not found.` | The app is not installed, or setup did not finish | Install or open the Mac app |
| `Access to the specified native messaging host is forbidden.` | The extension id is not in `allowed_origins` (code `not_allowed`): the manifest lost it, or an app older than the Chrome Web Store copy wrote it | Chrome can’t reach CreativeVault. Open CreativeVault on your Mac once. It lets Chrome in again. Still not working? Update CreativeVault. |
| The same message, in a copy of the extension whose id is neither the unpacked one nor the Chrome Web Store one (not in `EXTENSION_IDS`) | Another copy of the extension (code `other_copy`, decided in the extension) | Chrome can’t reach CreativeVault. This copy of the extension isn’t the one CreativeVault knows. Remove it and add the one from CreativeVault’s setup. |
| `Native host has exited.` | The app crashed or closed before replying | Try again |
| `Error when communicating with the native messaging host.` | The message was too big or the framing was wrong | Save a smaller part |

## Versioning

- `ping` returns the contract version as a string.
- Adding an optional field keeps version `1`. Both sides ignore fields they do not know. `kinds` in the ping reply, `files.text`, `files.results` the kinds `prompt`, `code` and `board`, the kind `note` with `editedAt`, and the kind `book` with `book`, were added this way.
- Adding a request type keeps version `1` too. An app that does not know a type replies `bad_request` ("Unknown message type …"), and the extension falls back. `createSpace`, `open` and the ping `shortcut` were added this way.
- Removing or renaming a field, or changing what one means, bumps the version. The extension compares the version from `ping` and asks the user to update whichever side is older.

## Where each side implements it

| Side | Code |
| --- | --- |
| Extension | `packages/core/src/messages.ts` (types, reply parsing, `validSpaceName`, `appLink`, `isAppLink`), used by `apps/extension/src/background` |
| Mac app | `apps/mac/Sources/CreativeVaultCore/NativeMessaging` (framing, host, manifest), run by `apps/mac/Sources/CreativeVaultHost`. Space names and colours in `LibraryStore.createSpace`, links in `Services/AppLink.swift` |
| Test double | `apps/extension/test/mock-host`, a mock host the extension tests talk to |

## Open points

Not part of the contract yet. Decide here before building them.

- A save whose `id` already exists in a different space. The idempotency rule above covers the same space only.
