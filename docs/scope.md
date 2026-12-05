# Scope

## Step 0: technical test (done)

Done on 14 November 2026. The notes and results are in `apps/extension/TECH-TEST.md`.

Prove the risky part before building the rest. A rough Chrome extension that:

1. Saves one section of a page: its HTML, the CSS that applies to it, and a screenshot.
2. Records one animation as a short video, and reads its timing (duration, easing, delay) when it is a CSS transition or animation.

What we learn: how clean the captured code is, which animations can be read as a recipe (CSS yes, JavaScript driven ones maybe not), and how big the files are. If this works, the rest is standard work.

## Version 1 (first release)

Chrome extension
- Pick an element on any page (⌃ ⇧ C), see it highlighted, click to save.
- Save a section with its code and screenshot.
- Save an image, all fonts of the page, all colours of the page, or just the link.
- Record an area as a short video in Motion, with its timing recipe (duration, easing, delay) when it is a CSS transition or animation.
- Posts and videos from X, Instagram, Threads, LinkedIn, YouTube, TikTok and other sites, saved as ideas with their link.
- Choose the space it goes to.
- Always dark: the capture interface on the page and the popup, whatever the Mac or the page is set to.

Mac app
- Setup flow: library folder, first space, extension, optional AI.
- Library: grid and list, spaces, kinds filter, search, starred, recent.
- Save detail: preview, source, type, Copy for AI, export colours and fonts.
- Websites page: every site saved from, and everything taken from each one.
- Drag and drop files into the library.
- Settings: general, library and storage, capture, Copy for AI, about.
- Light and dark mode.

Copy for AI
- Markdown with source, code, fonts, colours and the screenshot, for saves with code inside.
- Content as content: an animation as its video file and link, links, posts, videos and images as their title, link and picture.

Price
- Free, with no save limit, no key and no account. Free and open source under the GNU GPL, version 3 or later.

## Version 1.1

- Connect AI apps to the library through MCP, read only, from Settings › AI apps: Claude, Claude Code, Cursor, VS Code, Windsurf and Gemini CLI with one click, any other MCP app with copied settings. The MCP server is a helper inside the Mac app, so nothing else needs installing.
- ChatGPT keeps Copy for AI: its desktop app cannot start a helper on the Mac.

## Prompt, Code and Board saves

They ship as soon as the core contract, the Mac app and the extension work for them are merged together, not held for a version number.

Chrome extension
- Select text, then press the shortcut or use the right click menu to save it as a prompt or code. The language of code is read from the page, the file name or the code.
- A prompt can take the pictures next to it on the page as its results.

Mac app
- Prompt, Code and Board cards and details. Copy, Copy with variables, Edit, Open Text File.
- ⌘V with copied text makes a prompt or a code save; dragging a `.md`, `.txt`, skill or code file in imports it.
- Make a board from selected saves or dropped images, with captions and notes.
- Search reads the text of prompts and code and the captions of boards.

Copy for AI
- Prompts with their tool, settings and results on one sheet, code with its language, boards as one numbered sheet.

Later (phase B): video results, ⌘V for pictures and web addresses, reordering a board, Export Images.

## My own notes

Notes the user writes in the Mac app, like Apple Notes, each one a square card of its own in the library. Never captured from a website; the extension never sends one.

Mac app
- New Note in the File menu (⌥⌘N), the toolbar, an empty space and ⌘K, in the space or folder on screen. It opens for writing at once.
- An editor with Title, Heading, Subheading, Body and Monospaced, bold, italic, underline, strikethrough, bulleted, dashed and numbered lists, checklists with round checkboxes, and links. The first line is the title. It saves by itself, with undo.
- The text is `note.md`, plain Markdown in the note's folder, written through the same sync safe paths as every save; a note changed on two Macs keeps the newest edit and puts the other in the Trash as `<title> (older).md`, with a toast that says so. The editor looks at `note.md` before the first key after each save, so a version from another Mac shows before anything is typed over it. A `note.md` over 1 MB, written in another app, is shown as too long to edit and is never written over. Text that cannot be saved when a note closes goes to the Trash as `<title> (not saved).md`.
- Square cards on the note paper in Grid, a Notes pile in Stack, the Notes chip, Recent, Starred, search by their words, Copy Note and Copy for AI with the Markdown, move, drag, delete with Undo.

## Books and reading

Keep track of every book read and the passages worth keeping, like Readwise. Books are added in the Mac app only; the extension never sends one.

Mac app
- New Book (⌃⌘N, the toolbar, an empty space, ⌘K): search Open Library by title, author or ISBN and pick a result (cover, title, author and year), or add without searching. Offline, it says so and offers the manual way.
- A book page: the cover, title, author, To read, Reading or Finished, progress in pages or percent, started and finished days, and the highlights: add, edit, delete, reorder by page, copy one, Copy for AI for the whole book.
- Import Highlights from Kindle's My Clippings.txt or a Readwise CSV, by the File menu or a drop: grouped by book, new books made, no duplicates on a second import, a short summary. Open Library only when the person asks in the sheet.
- Cover cards the size of every other card, a Books pile in Stack, the Books chip, Recent, Starred, search by title, author and highlight text.
- Library › Reading: shelves by status and a daily review of three highlights.

Not yet: notes attached to a save or a book, articles and posts (they come in as Link saves), Apple Books, sync to Readwise.

## Not planned

- Accounts, cloud sync of our own (iCloud folder sync is enough), AI features inside the app.
