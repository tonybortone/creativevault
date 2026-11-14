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
| Size, extension to app | Chrome refuses messages over 64 MiB. The app may reply `too_big` for smaller ones it will not accept |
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

`freeSavesLeft` is optional: the number of free saves left while there is no licence. Leave it out once a licence is active. The extension shows it in the popup when it is there.

### listSpaces

Lists the spaces for the Save to picker.

```json
{ "type": "listSpaces" }
```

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
| `colour` | string | Space colour: one of `blue`, `green`, `orange`, `pink`, `purple`, `red`, `teal`, `yellow`, `indigo` (the accent names in `packages/tokens`). The extension shows any other value as `blue` |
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
- Every entry in `files` is optional. Send only what the kind has: a link save sends none, a section sends the first four.
- The app writes the files to their standard names and fills `save.files` itself:

| `files` key | Written to | Format |
| --- | --- | --- |
| `screenshot` | `screenshot.png` | PNG data URL |
| `preview` | `preview.webp` | WebP data URL, 600 px wide |
| `html` | `code/index.html` | Plain text |
| `css` | `code/styles.css` | Plain text |
| `favicon` | `favicon.<ext>` | Image data URL |
| `video` | `motion.<ext>` | Video data URL (WebM, MP4 or QuickTime), motion saves in version 1.1 |

- `path` in the reply is relative to the library folder. The folder name follows `docs/spec.md`, section 1: date, slug, short id.
- The app writes the save completely or not at all. A failed save leaves no folder behind.

## Errors

Any request can fail with:

```json
{ "ok": false, "error": { "code": "no_space", "message": "The space \"inspiration\" does not exist." } }
```

| Code | When | What the extension shows |
| --- | --- | --- |
| `no_space` | `save.space` is not a space in the library, or the library has no spaces yet | The Save to picker again, with fresh spaces |
| `too_big` | The decoded files are over 50 MB | Save without the screenshot, or a smaller part |
| `write_failed` | The folder could not be written (disk full, no permission, library folder missing) | Try again, open the Mac app |
| `trial_ended` | The 20 free saves are used and there is no licence. Nothing is written | Open the Mac app to buy a licence |
| `bad_request` | The app cannot read the request: not JSON, no or unknown `type`, or a `save` that does not match the schema | Something went wrong, try again. This is a bug on one side |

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

- `grey` as a space colour: the Mac app offers it, but there is no grey accent token and the extension does not list it.
