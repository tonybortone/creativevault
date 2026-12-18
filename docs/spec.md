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
      2026-11-15-neon-fox-portrait-01JF3.../
        save.json           a prompt save
        prompt.txt          the prompt (prompt.md when it is Markdown)
        results/            what the prompt made: 1.png, 2.png … up to 12
      2026-11-15-usedebounce-01JF3.../
        save.json           a code save
        code/snippet.ts     the code, its extension from the language
      2026-11-15-mira-character-sheet-01JF3.../
        save.json           a board save
        preview.jpg         the cover, drawn by the app from the first four pictures
        board/              the pictures: 1.jpg, 2.png … up to 60
      2026-11-24-trip-to-lisbon-01M87.../
        save.json           a note, written in the app
        note.md             the note's Markdown, the single truth of its text
      2026-11-25-walden-01M8B2.../
        save.json           a book, added in the app
        highlights.md       its highlights, the single truth of them
        cover.jpg           its cover, when it has one
```

Rules
- A space is a folder. Moving a save between spaces moves its folder.
- Save folder names start with the date and a slug, then a short unique id, so they sort well in Finder.
- `save.json` is the only required file. Everything else is optional and listed in it.
- The text of a prompt, a code save or a note is a plain file next to `save.json`, UTF 8 with LF line ends, so it opens in any editor and an agent can read it. `files.text` names it, and readers open that path.
- A book's `highlights.md` is Markdown any editor, search tool or agent reads, UTF 8 with LF line ends. Its first block is the header: `# <title>`, then the authors joined by `, ` when there are any. Every other block, separated by a blank line, is one highlight in order: its passage as quote lines (`> ` then the text; a lone `>` is an empty line inside it), then an optional details line with any of `Page <page>`, `Location <location>` and `Added <YYYY-MM-DD>` joined by ` · `, then optional `Note: ` lines, the reader's own note. A block with a note and no passage is a note on its own. A line a reader does not know is kept: as the passage while no line had a quote mark, else as the note. The app writes the whole file again on each change, always from the file as it is then: a change names the highlight it is about, never its place in a list read earlier. While the file is not on this Mac yet (in iCloud or Dropbox only), or is larger than a book holds (5 MB), the app never writes it; the book page says so and offers no edits, and an import leaves that book for later. Two Macs' copies are merged, never one thrown away: the file keeps its highlights and takes in those of each conflict copy and iCloud version it lacks (the same passage, whatever its spaces, case and quote marks, is one highlight), and the copies go to the Trash. A highlight deleted on one Mac while the other still had it can come back; none is lost. An import adds only highlights not there yet, joins a note made later to its highlight, and puts a passage made longer on the Kindle in the place of the shorter one; applying it again adds nothing twice. `schema/fixtures/highlights-markdown.json` holds the cases: the Mac app and `packages/core` agree on the parse cases, and the render cases check the Mac app's writer only. Example:

  ```
  # Walden
  Henry David Thoreau

  > Our life is frittered away by detail.
  > Simplify, simplify.
  Page 92 · Added 2026-11-12
  Note: The whole book in one line.
  ```
- A note's `note.md` holds one paragraph per line: `# Title`, `## Heading`, `### Subheading`, body lines, `* ` bulleted, `- ` dashed and `1. ` numbered items (a tab per indent), `- [ ]` and `- [x]` checklist items, monospaced lines in a fence, `**bold**`, `*italic*`, `<u>underline</u>`, `~~strikethrough~~` and `[links](https://…)`. Characters that would read as Markdown are escaped with a backslash. The first line with words in it is the note's title.
- Deleting a save moves its folder to the macOS Trash.
- Each Mac keeps its search index and caches in `~/Library/Application Support/CreativeVault/Libraries/`, never in the library, so nothing extra syncs.

## 2. What a save is

See `schema/save.schema.json`. Main fields:

| Field | Meaning |
| --- | --- |
| `id` | Unique id (ULID) |
| `kind` | `section`, `image`, `icon`, `font`, `colours`, `link`, `page`, `motion`, `post`, `video`. Then `prompt` (a prompt for an AI tool, a skill file, any `.md` or `.txt`), `code` (a snippet) `board` (several pictures with captions, made in the app) `note` (the user's own writing, made in the app, never captured) and `book` (a book the user reads, added in the app, never captured) |
| `title` | Short name, editable |
| `source` | `url`, `domain` (never empty, `This Mac` for files and imports), `title` of the page, `favicon` file |
| `space` | Space folder name |
| `createdAt` | ISO date |
| `starred` | true or false |
| `files` | Paths of preview, screenshot, code, original image, fonts; `text` and `results` for prompts and code; `text` (`note.md`) for notes; `text` (`highlights.md`) and `preview` (`cover.jpg`) for books |
| `colours` | List of `{ name, hex, role, coverage }` for colour saves |
| `fonts` | List of `{ family, weights, usage }` for font saves |
| `motion` | `{ video, duration, easing, delay, properties, trigger }` |
| `prompt` | `{ tool, toolName, format, settings, variables, skill, nextResult }` for prompt saves. `tool` is where the prompt was written (`midjourney`, `kling`, `veo`, `runway`, `sora`, `claude`, `chatgpt` or `other`), shown as text only |
| `code` | `{ language, languageFrom, fileName, lines, partial }` for code saves |
| `board` | `{ items: [{ file, caption, sourceURL, from, width, height }], nextNumber }` for board saves, at most 60 pictures |
| `note` | Optional user note |
| `book` | `{ authors, status, startedOn, finishedOn, pages, currentPage, percent, isbn, openLibrary, year }` for book saves. `status` is `toRead`, `reading` or `finished` (missing reads as `toRead`; another word of 1 to 32 letters is a newer app's, kept as written and read as `toRead`); the dates are days, `YYYY-MM-DD`; `percent` (0 to 100) is for a book read by percent; `openLibrary` is the Open Library work (`OL…W`) or edition (`OL…M`) it was found as |
| `editedAt` | ISO date the text of a note or the highlights or details of a book last changed. Recent counts a note or a book by it |

## 3. Extension

Flow
1. The user presses ⌃⇧C, or clicks the toolbar button and Start capturing. The capture bar at the bottom of the page holds every kind: Section, Area, Motion, Image, then Fonts and colours, Whole page and Link, then Done. Area saves exactly a rectangle the user drags, as a section. In Motion, a part or a dragged area can be recorded, up to 30 seconds, and the video of just that area is saved with the timing. A recorded save's `preview.webp` and `screenshot.png` are a frame of that video, the first that is not blank, never a screenshot taken after Save to; its `box` is the recorded rectangle, the whole of that frame. On the Mac its picture is a frame of the recording too, made once and kept in this Mac's caches (a JPEG beside the search records), never in the library, and used everywhere the save's picture shows, Make Board included; `preview.webp` stands in only until that frame is made, so older saves need no change, and a frame made before stays when iCloud takes the video back off this Mac. Frames of deleted saves go with their search records. A Motion save, or a save of a video, is never named after a player's button or time (Play, Pause (k), Riproduci, 0:05, LIVE): inside a post (X, Threads, Bluesky, Mastodon, LinkedIn, Instagram) it is the author and the post's first words, else the nearest heading, the page title without its site, or "Video from" the site; a part named like a button with no video by it keeps its name. A post is an article with a time stamp link to a post's own address on one of those sites, never a blog's or a Substack's article. A part saved inside a post in a feed keeps the post's own address as `source.url` (the link around its time stamp, only on the same site), with the page's title and domain as they were; inside a quoted post it keeps the page's address. Link saves the page's address, title and sharing picture; for a post whose page names none (x.com), the cover of its video (its poster, else its first large picture), never the video itself, then a screenshot of the window.
2. A content script highlights the element under the cursor. ↑ selects the parent, ↓ the child, Esc stops.
3. On click, the content script collects: outer HTML, the computed CSS that applies to the element and its children, fonts and colours used, the element box.
4. The service worker takes a screenshot of the visible tab and crops it to the element box.
5. The user picks a space in the Save to picker.
6. The extension sends the save to the Mac app through native messaging. The app writes it to the folder and replies with the result.

Pages Chrome does not allow (chrome:// pages, the Web Store, some protected video) show the Can't capture state.

## 4. Mac app

- Watches the library folder, so changes from Finder or another Mac appear live.
- Builds a search index on this Mac, in Application Support (title, domain, kind, space, note, words in code, colours, fonts and the words in pictures). Each result says why it matched.
- The library toolbar has two groups with a wider gap between them. How the page is shown: Sort, which says the current order ("Newest"), then List, Grid and Stack. What can be made: New note, New book, then Open Chrome, the black one, last. Every button says what it does; shortcuts are in the tooltips. In Stack, Sort stays in place, disabled ("Stack is grouped by website"). On a narrow window the Sort word folds to its icon first, then the words of New note and New book; a folded button keeps its tooltip and VoiceOver label. The buttons come first: the page title that shows in the toolbar after scrolling takes only the room they leave, cut short when needed and left out when less than a few words would fit, so scrolling never folds or moves a button.
- Websites: one per main site. The main site is the registrable domain of `source.domain` (`MainSite` in CreativeVaultCore): `designnotes.substack.com` and `substack.com` are one `substack.com` website, `m.youtube.com` is `youtube.com`, `news.bbc.co.uk` is `bbc.co.uk` (two part country suffixes such as `co.uk`, `com.au` or `co.jp` come from a small list in the app, no download). Hosting platforms such as `github.io`, `vercel.app` or `medium.com` follow the same rule. A short alias list joins one site under two names: `twitter.com` is `x.com`, `youtu.be` is `youtube.com`, `threads.com` is `threads.net`. Left as they are: an IP address, `localhost`, a single label host, a host with a port and `This Mac`. The Websites page, a website's page, Stack piles, Sort by Website, the search site filter and ⌘K group by the main site; searching a writer's name (`designnotes`) still finds the Substack website. A website's icon is the favicon of a save from the main host itself, else the newest save's. A board made from pictures of one main site under several hosts (two Substack writers) takes the main site as its source, so it sits on that website's page; from one host it keeps that host. `source.domain` keeps the full host and is never rewritten: a save's source line, Open on…, Copy for AI and the source panel show it, so a save still says whose writing it is. An older route or remembered sort for a host (`website/designnotes.substack.com`) opens its main site.
- Notes: File › New Note (⌥⌘N), New note in the toolbar, an empty space or ⌘K make an empty note in the space or folder on screen and open it for writing. The editor (an AppKit text view) has Title, Heading, Subheading, Body and Monospaced, bold, italic, underline, strikethrough, bulleted, dashed and numbered lists, checklists with round checkboxes and links, with a format bar and the Format menu. It saves `note.md` by itself a moment after typing stops, when the note closes and when the app quits, always where the note is now (after Move To or a folder rename it is found again by its id; a note in the Trash is never written again). When a note closes, its folder takes its title. Cut, copy, paste and drag inside notes keep every style; text from other apps comes in plain. Each note has its own undo, apart from the window's. A note holds up to 1 MB of Markdown: typing past it is refused. Notes show as square cards on the note paper, search finds them by their words, and Copy for AI copies their Markdown.
- Books: File › New Book (⌃⌘N), New book in the toolbar, an empty space, the page menu or ⌘K open New Book: one search field that searches Open Library (openlibrary.org, its search and covers.openlibrary.org) by title, author or ISBN a moment after typing stops, sending only what was typed. Results show the cover, title, author and year; picking one fills the book and downloads its cover. Add without searching types the title, authors and pages by hand; offline, the sheet says so and offers the same. The book goes in the space or folder on screen, or the sheet asks which space. Nothing else ever reaches Open Library.
- A book opens as its own page: the cover large (Change cover takes any picture, kept as `cover.jpg`), the title and authors to edit in place, To read, Reading or Finished, progress as a page of the pages or a percent with a calm bar, the started and finished days, Copy for AI, then the highlights: add (the passage, a note, a page and a location), edit, delete with Undo, move up or down, sort by page, copy one. Every change is written as it is made.
- File › Import Highlights…, or a file dropped on the window: Kindle's `My Clippings.txt` (highlights, clips and notes; bookmarks skipped; a note joins the highlight at its location; a highlight made longer on the Kindle keeps only the longer one) or a Readwise CSV export. The sheet lists the books, makes the ones not in the library yet, adds only highlights not there already, so a second import adds nothing, and says so ("12 books, 340 highlights, 3 already there"). Looking up covers and details on Open Library is off unless the person ticks it in the sheet; then each new book's title and first author are searched.
- Library › Reading: every book on shelves (Reading, To read, Finished) and the daily review on top: three highlights picked for the day from different books, the same all day and new ones tomorrow, each with Copy and Open book. Nothing about it is stored.
- A book card is the same size as every other card: its cover stands at 2 by 3, centred in the picture with a calm margin and a soft shadow (a cover typeset from the tokens when there is no picture, on a quiet wash of its tone), then the title and one line with the first author and the status ("James Clear · Reading 27%"), and a thin progress line along the foot of the picture while reading. The List says the authors and the status instead of "This Mac", and ⌘K says "by" the first two authors. ⌘K finds New book, Show Reading and Import highlights by words such as "books", "reading", "import", "kindle" and "highlights"; one or two letters alone offer no actions. A small typeset cover fits its title and first author inside its height: short of room the title gives up a line, then the author is left out. Stack has a Books pile. Search finds books by title, author ("by author") and the words of their highlights and notes ("in highlights").
- Makes boards from selected saves or dropped images. ⌘V with copied text makes a prompt or a code save; dragging a `.md`, `.txt`, skill or code file in imports it as one.
- Copy for AI copies a save by what it is (format below), the same from the card, the menus, the inspector, ⇧⌘C and the book page, always as one clipboard item: saves with code inside give their Markdown with the screenshot, an animation gives what the person picks, its video file and its link or its code and timing, links, posts, videos and images give their title, link and picture.
- Copy for AI on a whole space or a folder of one makes one PDF with every save in it, pictures included, and puts it on the clipboard, so one paste in a chat shares them all (format below). It is a button at the top of the space's or folder's page (⇧⌘C while no save, dialog or search is open and no two saves are selected) and a line in the space and folder menus, also for VoiceOver. It takes everything in the space, whatever chip or website the page is filtered to. While the PDF is made the button says "Preparing…" and a toast counts the saves and stays; then the toast says what went: "Copied for AI: all 48 saves in one PDF. Paste it in your AI chat." When something else was copied meanwhile, that stays on the clipboard and the toast says "The PDF of <name> is ready." with a Copy button, and stays until it is used or closed, or another space is copied. Opening another library stops it, and when the library folder can't be found the toast says so and the clipboard is left alone. Saves whose files are still on their way from the cloud are asked for and left out, and the toast and the PDF say how many.
- An animation is shared by choice, each time: Copy video and Copy code are two buttons at the foot of its inspector (Copy video, the primary, on ⇧⌘C), Copy on its card opens a small menu with Copy Video and Copy Code, and its right click and … menus and VoiceOver's actions list both. A save with only one of them shows that one; with neither it keeps Copy for AI, which copies its link. Nothing is remembered between copies. Dragging it out is unchanged (its layers, or Option for the folder).
- Everything an animation shows fits its box at any window size. On its card the recording sits whole at its own shape, tall, square or wide, never cut by the card's edge. In the detail the recording sits whole in the middle of the room the window leaves, at its own shape with no black bars, never past one video pixel per point, then the play button, the scrubber and the time, as wide as its longest value. When the save has code, Recording and Code tabs sit above it. The inspector lists the timing: a short value beside its label, a longer list (several easings or properties) under it, one item per line, never broken in the middle of a word.
- Exports: colours as CSS variables, Tailwind theme, JSON tokens and Adobe swatches (.ase); fonts as CSS.
- Copy for Figma and Copy for Webflow turn a section, page or animation into editable layers. They are in the menus, in Copy as layers in the inspector and in the Edit menu, and ⌃⌘C copies for Figma. The layers are boxes, real text and images cut from the save's own screenshot. Nothing is loaded from the network.
- When a save cannot make good layers, Copy for Figma pastes its own picture as one image layer instead, and the toast says why. That happens when the save is images, video or embeds (they load from the website, so the render never shows them), when its render does not fit its screenshot, or when grey boxes would cover much of it.
- Copy for Figma puts an SVG on the clipboard. An icon gives its SVG, and a colours save gives swatches. Scripts, outside links and event handlers are removed from every SVG.
- Copy for Webflow puts Webflow's own clipboard data there, for the Webflow Designer in Chrome, Arc, Dia, Edge or Brave. Safari cannot read it. Images stay links to the website they came from, so Webflow loads them from there.
- Dragging a section, page, animation, icon or colours save into another app gives its layers as an .svg file once they are made. An image save gives a copy of its original file, named after the save. An SVG image gives a cleaned copy, with scripts and outside links removed. They are made when a card is hovered, selected or opened, and for each new capture; until then a drag gives the save folder. Holding Option before the drag starts always gives the save folder. Prompts, code, notes and books still drop as text.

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

That is a save with code inside: a section, a page, an icon (its SVG code), and the fonts and colours saves. What is included follows Settings › Copy for AI: Code, Screenshot, Fonts and colours, Source link, Markdown or JSON.

Every other save pastes its content, never code and never wrapper lines, except an animation shared as its code (below) (`schema/fixtures/copy-for-ai-kinds.json`, checked by the Mac app and by `packages/core`):

- An animation (`motion`) shares what the person picks each time (section 4): its video, or its code. Plain Copy for AI and ⇧⌘C share the video when it has one, else the code; with neither it pastes its link.
- The video pastes only the animation: its video (`files.video` or `motion.video`, `.mp4` or `.webm` as saved) as a file, and its link as the text. No HTML, CSS, motion recipe, fonts, colours, screenshot or heading. The clipboard item holds `public.file-url` and the link as plain text, so one paste in a browser chat or the ChatGPT and Claude apps attaches the video. The file is a copy named after the save's title (`Mara Pod shapes dev.mp4`), an APFS clone where the volume allows it, in `Clipboard/<save id>/` in the app's Application Support folder, never in the library; the same video is reused and only the 3 newest copies are kept. A video still downloading waits like every other file. Without a video file it copies the link and the toast says so. An animation imported from a file has no link, so it pastes the video alone.
- The code pastes like a section's code: `## <title> (animation)`, `Source:` when that setting is on, `Motion:` with its timing (`420 ms, ease-out, delay 80ms, on hover, animates transform, opacity`), fonts and colours when that setting is on, the HTML and CSS in fences whatever the Code setting (they are what was asked for), then `Screenshot: attached` with a frame of its recording as PNG on the same item when Screenshot is on. Never the video file. In JSON: `{ "title", "kind": "motion", "source", "motion": { "durationMs", "easing", "delay", "trigger", "properties" }, "fonts", "colours", "code": { "html", "css" }, "screenshot": "attached" }`, with `fonts` and `colours` only when that setting is on. The toast says what went: "Copied for AI: the code, its timing and a screenshot". The code share is the Mac app's own (tested in `MotionShareTests`); the shared fixture and `packages/core` cover the video.
- A link, post or video (a Substack article, an X or Instagram post, YouTube) pastes its title and its link as two plain lines, then `Note:` when it has one, with its picture (`preview.webp`) on the same item as PNG when Screenshot is on.
- An image pastes the image itself (the original file as PNG, else the preview) with its title and link as text.
- The link is part of what these saves are, so they keep it whatever the Source link setting (an animation's code follows the setting, like a section). A stand in source (`file:clipboard`, `file:<name>`) is never pasted.
- JSON follows the same rules: `{ "title", "kind", "link", "video": "attached" }` for an animation's video (its code uses the JSON above), `"note"` and `"picture": "attached"` for links, posts and videos, `"image": "attached"` for an image, and no code keys.
- The toast says what went, true in every case: "Copied for AI: the video and its link", "the link and its picture", "the image and its link", "the link. This animation has no video file".

Settings › Copy for AI has no Motion recipe row: only animations carry their timing, and Copy code always includes it. `copyForAI.motion` stays in `library.json` so older settings still read.

The extension's receipt (its Copy for AI button and the C key) copies the same text with `packages/core`. A browser clipboard cannot hold a file, so for an animation it copies the link and says "Link copied. Open it in CreativeVault to copy the video."

A prompt adds its tool, settings, the variable names and the text in a fence, then `Results:` with the number of pictures attached (one, or several on one sheet). A skill reads `(skill)` with a `Description:` line. Code adds `Language:`, `File:` and the code in a fence of its language, always. A board lists its pictures numbered, with their captions and sites, the first 12 attached as one sheet. A note is its own Markdown, as written. A book gives its authors, status and progress, dates, year, ISBN and Open Library link, then `Highlights (n):` and its `highlights.md` without the header (`schema/fixtures/book-copy-for-ai.json`). Keys and passwords in prompt, code, note and highlights text are masked (`[secret removed]`); the file on disk keeps the text as written.

A whole space or folder is one PDF (`SpaceForAI` and `SpacePDF` in CreativeVaultCore), since a browser chat takes only the first file of a paste and an AI looks at the pictures of a PDF page by page:

- The clipboard item holds `public.file-url` of the PDF, named after the space, and one line of text: `<name>: 48 saves from CreativeVault (32 sections, 14 animations, 2 links)`. The file sits in `Clipboard/` in Application Support with the video copies, never in the library, and only the 3 newest are kept.
- First page: the name, how many saves of each kind, what is not in the file, the colours and fonts used most, then every save by number and title. Saves go newest first, and a save keeps its number everywhere in the file.
- Then the pictures: each save with its number, title and kind, its picture as large as the page allows, and its details (source, timing, fonts, colours, size, note, folder). A save with pictures takes one place for every 12 of them; up to 50 places have a page each, more share one, 2 to 12 a page, also when the details on roomier pages would leave the person's own texts too little room. Details that do not fit there go to the text pages. An animation is 6 frames of its recording in order, each with its time, since chats do not play video. A picture too tall to read whole is cut in parts side by side. Boards and prompt results show all their pictures, 12 at a time. A picture that cannot be read keeps its place and says so.
- Then the words, in columns, in the order of the numbers: long details, the text of prompts, code saves, notes and highlights, and the HTML and CSS of sections, pages and animations without their `@font-face` rules. Details and texts get room first, then the code, each the shortest first, so the most saves are whole.
- Never more than 100 pages, past which Claude reads a PDF's words only, and never more than about 130,000 tokens, so a chat keeps room to talk about it. The file says what does not fit: the numbers of the saves whose code was too long (how many of each kind, when the numbers would fill the page), a text cut short and by how much, details that end in "…", and how many of the oldest saves are missing (it holds at most 600 places with pictures and 1,000 saves, fewer when they have much to say).
- Settings › Copy for AI applies as for one save: Code, Screenshot, Fonts and colours, Source link. Images and recordings of animations always go, with their link; an animation without a recording follows the settings like a section. The format setting does not apply.
- Keys and passwords are masked in titles, details and texts, as Copy for AI does for one note. Links, and the code of a section, a page or an animation, go as they were saved.

## 6. MCP server (1.1)

Read only tools:
- `search_saves(query, kind?, space?, site?)` returns titles, ids, sources.
- `get_save(id)` returns the Copy for AI Markdown plus file paths.
- `list_spaces()` and `list_sites()`. Sites are main sites, as in the app (section 4), and `site` filters by the main site of the name given.

Optional write tool, off by default: `add_save(url, space)`.

## 7. Licence

- CreativeVault is free and open source under the GNU GPL, version 3 or later (SPDX `GPL-3.0-or-later`).
- There is no save limit, no licence key and no account. The app makes no network call for a licence.
- Settings › About shows the version, the licence, the copyright and a link to the source.
- Older builds kept a save counter in the login Keychain (`com.designcheer.creativevault.licence`) and in `licence.json` in Application Support. Nothing reads them any more, and the app never deletes them.

## 8. Accessibility

- Every action has a keyboard path, hover actions also show on focus.
- Text contrast at least 4.5:1 in light and dark, no text under 12 px.
- Reduced motion replaces travel with a short fade.
