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

The Mac app installs the host during setup, at:

```
~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.designcheer.creativevault.json
```

```json
{
  "name": "com.designcheer.creativevault",
  "description": "CreativeVault",
  "path": "/Applications/CreativeVault.app/Contents/MacOS/<host executable>",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://<extension id>/"]
}
```

`path` must be absolute. `allowed_origins` lists the extension id. Keep the id stable in development with a `key` in the extension manifest.

## Requests and replies

Every request has a `type`. Every reply has `ok`.

### ping

Checks that the app is installed and which contract version it speaks. The extension pings before its first save.

```json
{ "type": "ping" }
```

```json
{ "ok": true, "version": "1", "freeSavesLeft": 7 }
```

`freeSavesLeft` is optional: an integer, the number of free saves left while there is no licence. The app leaves it out once a licence is active. The extension shows it in the popup when it is there.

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
- `save.id` is an idempotency key. When a save with the same `id` already exists in the same space, the app replies `ok` with the existing `path`, writes nothing and counts nothing. This check comes before the trial check, so retrying a save whose reply was lost never ends in `trial_ended`.
- Every entry in `files` is optional. Send only what the kind has: a link save sends none, a section sends the first four, an image save adds `image`, a font save adds `fonts`.
- The app writes the files to the names below and fills `save.files` with their relative paths: `files.image` is `image.<ext>`, `files.fonts` lists `fonts/<name>` for each font. When it writes a favicon, it also sets `source.favicon` to that file's relative path:

| `files` key | Written to | Format |
| --- | --- | --- |
| `screenshot` | `screenshot.png` | PNG data URL |
| `preview` | `preview.webp` | WebP data URL of the element alone: cropped tightly to its border box plus its shadow, centred, captured at the device pixel ratio (2x minimum), up to 2400 px on the long side |
| `html` | `code/index.html` | Plain text |
| `css` | `code/styles.css` | Plain text |
| `image` | `image.<ext>` | Data URL of the original image bytes, as the page serves them, up to 20 MB. Any web image type; the extension follows the type: `png`, `jpg` (`image/jpeg`), `gif`, `webp`, `avif`, `svg` (`image/svg+xml`), `ico` (`image/x-icon`, `image/vnd.microsoft.icon`) |
| `fonts` | `fonts/<name>` | List of `{ "name": "Inter-SemiBold.woff2", "data": "data:font/woff2;base64,..." }`, at most 10 files, each up to 5 MB. Type `font/woff2`, `font/woff`, `font/ttf` or `font/otf`, matching the name |
| `favicon` | `favicon.png` | PNG data URL: the site's best icon, rendered to 128 px |
| `video` | `motion.<ext>` | Video data URL (WebM, MP4 or QuickTime), motion saves in version 1.1 |

- `fonts` only holds font files the page itself serves and allows to load: the files it loads through `@font-face`, fetched from the same origin or where CORS allows it. The extension never guesses a font URL, and leaves out a font it cannot fetch.
- A font `name` is a plain file name: unique in the save, at most 100 characters, no `/` or `\`, not starting with `.`, ending in `.woff2`, `.woff`, `.ttf` or `.otf`. Any other name is a `bad_request`, so nothing is ever written outside the save folder.
- An SVG image is written as it is. The app shows it only as an image, never as a document, so a script inside it never runs.
- The limits are on decoded bytes. The extension stays within them. The app replies `too_big` when the image is over 20 MB, a font is over 5 MB, there are more than 10 fonts, or all files together are over 50 MB.

- `path` in the reply is relative to the library folder. The folder name follows `docs/spec.md`, section 1: date, slug, short id.
- The app writes the save completely or not at all. A failed save leaves no folder behind.

## Errors

Any request can fail with:

```json
{ "ok": false, "error": { "code": "no_space", "message": "The space \"inspiration\" does not exist." } }
```

| Code | When | What the extension shows |
| --- | --- | --- |
| `library_missing` | No library folder is chosen yet, or the chosen folder is missing. Returned by `listSpaces` and `save` | Open the Mac app to choose the library folder |
| `no_space` | `save.space` is not a space in the library | The Save to picker again, with fresh spaces |
| `too_big` | The decoded files are over 50 MB in total, or one is over its own limit (image 20 MB, font 5 MB, 10 fonts) | Save without the screenshot, or a smaller part |
| `write_failed` | The save could not be written (disk full, no permission) | Try again, open the Mac app |
| `trial_ended` | The 20 free saves are used and there is no licence. Nothing is written | Open the Mac app to buy a licence |
| `bad_request` | A request the app cannot read (not JSON, no or unknown `type`), a `save` that breaks the schema, or a file it cannot take (a font name outside the rules, a data URL of the wrong type) | Something went wrong, try again. This is a bug on one side |

`message` is plain English for logs. The extension shows its own text for each code.

### When the app is not reachable

These come from Chrome, not from the app, as `chrome.runtime.lastError`:

| Chrome message | Meaning | What the extension shows |
| --- | --- | --- |
| `Specified native messaging host not found.` | The app is not installed, or setup did not finish | Install or open the Mac app |
| `Access to the specified native messaging host is forbidden.` | The extension id is not in `allowed_origins` | Reinstall from the Mac app setup |
| `Native host has exited.` | The app crashed or closed before replying | Try again |
| `Error when communicating with the native messaging host.` | The message was too big or the framing was wrong | Save a smaller part |

## Versioning

- `ping` returns the contract version as a string.
- Adding an optional field keeps version `1`. Both sides ignore fields they do not know.
- Removing or renaming a field, or changing what one means, bumps the version. The extension compares the version from `ping` and asks the user to update whichever side is older.

## Where each side implements it

| Side | Code |
| --- | --- |
| Extension | `packages/core/src/messages.ts` (types and reply parsing), used by `apps/extension/src/background` |
| Mac app | `apps/mac/Sources/CreativeVaultCore/NativeMessaging` (framing, host, manifest), run by `apps/mac/Sources/CreativeVaultHost` |
| Test double | `apps/extension/test/mock-host`, a mock host the extension tests talk to |

## Open points

Not part of the contract yet. Decide here before building them.

- A save whose `id` already exists in a different space. The idempotency rule above covers the same space only.
