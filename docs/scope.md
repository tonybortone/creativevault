# Scope

## Step 0: technical test (about one week)

Prove the risky part before building the rest. A rough Chrome extension that:

1. Saves one section of a page: its HTML, the CSS that applies to it, and a screenshot.
2. Records one animation as a short video, and reads its timing (duration, easing, delay) when it is a CSS transition or animation.

What we learn: how clean the captured code is, which animations can be read as a recipe (CSS yes, JavaScript driven ones maybe not), and how big the files are. If this works, the rest is standard work.

## Version 1 (first paid release)

Chrome extension
- Pick an element on any page (⌥ C), see it highlighted, click to save.
- Save a section with its code and screenshot.
- Save an image, all fonts of the page, all colours of the page, or just the link.
- Choose the space it goes to.

Mac app
- Setup flow: library folder, first space, extension, optional AI.
- Library: grid and list, spaces, kinds filter, search, starred, recent.
- Save detail: preview, source, type, Copy for AI, export colours and fonts.
- Settings: general, library and storage, capture, Copy for AI, licence.
- Light and dark mode.

Copy for AI
- Markdown with source, code, fonts, colours and the screenshot.

Licence
- Free for the first 20 saves, then 49 € once, up to 3 Macs.

## Version 1.1

- Motion recording with its timing recipe.
- MCP connection for Claude, ChatGPT, Gemini and Cursor.
- Content pages: posts and videos from X, Substack, LinkedIn, Threads, Instagram, YouTube, TikTok, saved as ideas.
- Websites page.
- Drag and drop files into the library.

## Not planned

- Accounts, cloud sync of our own (iCloud folder sync is enough), AI features inside the app.
