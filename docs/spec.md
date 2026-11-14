# Build spec

The short version of how CreativeVault works. Version 1 unless marked 1.1.

## 1. The library folder

The user picks the folder in setup (default `~/Library/Mobile Documents/com~apple~CloudDocs/CreativeVault`, shown as iCloud Drive › CreativeVault).

```
CreativeVault/
  library.json              library version, settings shared across Macs
  spaces/
    inspiration/
      space.json            name, colour, created
      2026-11-13-linear-hero-01JD8.../
        save.json           the save, see schema/save.schema.json
        preview.webp        the element alone, up to 2400 px on the long side
        image.<ext>         an image save: the original image, as the page serves it
        favicon.png         the site's icon, 128 px
        screenshot.png      full size capture
        code/
          index.html
          styles.css
        fonts/              font files the page serves and allows to load, up to 10
  .creativevault/           app cache and search index, safe to delete
```

Rules
- A space is a folder. Moving a save between spaces moves its folder.
- Save folder names start with the date and a slug, then a short unique id, so they sort well in Finder.
- `save.json` is the only required file. Everything else is optional and listed in it.
- Deleting a save moves its folder to the macOS Trash.

## 2. What a save is

See `schema/save.schema.json`. Main fields:

| Field | Meaning |
| --- | --- |
| `id` | Unique id (ULID) |
| `kind` | `section`, `image`, `icon`, `font`, `colours`, `link`, `page`, and in 1.1 `motion`, `post`, `video` |
| `title` | Short name, editable |
| `source` | `url`, `domain` (never empty, `This Mac` for files and imports), `title` of the page, `favicon` file |
| `space` | Space folder name |
| `createdAt` | ISO date |
| `starred` | true or false |
| `files` | Paths of preview, screenshot, code, original image, fonts |
| `colours` | List of `{ name, hex, role, coverage }` for colour saves |
| `fonts` | List of `{ family, weights, usage }` for font saves |
| `motion` | 1.1: `{ video, duration, easing, delay, properties, trigger }` |
| `note` | Optional user note |

## 3. Extension

Flow
1. The user presses ⌥ C or clicks Pick something on this page.
2. A content script highlights the element under the cursor. ↑ selects the parent, ↓ the child, Esc stops.
3. On click, the content script collects: outer HTML, the computed CSS that applies to the element and its children, fonts and colours used, the element box.
4. The service worker takes a screenshot of the visible tab and crops it to the element box.
5. The user picks a space in the Save to picker.
6. The extension sends the save to the Mac app through native messaging. The app writes it to the folder and replies with the result.

Pages Chrome does not allow (chrome:// pages, the Web Store, some protected video) show the Can't capture state.

## 4. Mac app

- Watches the library folder, so changes from Finder or another Mac appear live.
- Builds a search index in `.creativevault/` (title, domain, kind, space, note, text found in code).
- Copy for AI builds Markdown (format below) and puts it on the clipboard with the screenshot.
- Exports: colours as CSS variables, Tailwind theme, JSON tokens, Adobe swatches (.ase); fonts as CSS.

## 5. Copy for AI format

```
## Linear hero (section)
Source: https://linear.app
Fonts: Inter 600, Inter 400
Colours: #0A0A0A, #5E6AD2, #F7F8F8
```html
<section class="hero">…</section>
```
Screenshot: attached
```

What is included follows Settings › Copy for AI.

## 6. MCP server (1.1)

Read only tools:
- `search_saves(query, kind?, space?, site?)` returns titles, ids, sources.
- `get_save(id)` returns the Copy for AI Markdown plus file paths.
- `list_spaces()` and `list_sites()`.

Optional write tool, off by default: `add_save(url, space)`.

## 7. Licence

- Count saves locally. After 20 the app shows the Trial ended dialog, the library stays readable.
- A licence key unlocks it, checked once online at activation, then offline. Up to 3 Macs.

## 8. Accessibility

- Every action has a keyboard path, hover actions also show on focus.
- Text contrast at least 4.5:1 in light and dark, no text under 12 px.
- Reduced motion replaces travel with a short fade.
