# MCP server

Connects an AI app (Claude, Claude Code, Cursor, or any app that speaks MCP) to your CreativeVault library, so it can see a whole space at once: every save's picture, and its exact HTML, CSS, colours, fonts and motion timings. Read only: it never changes, moves or deletes a file.

## Set it up

You need Node.js 22.13 or later. Build the server once:

```bash
cd packages/mcp && npm install && npm run build
```

That makes `packages/mcp/dist/creativevault-mcp.js`, one file with everything inside. Use its full path below.

**Claude desktop.** Settings, Developer, Edit Config, then add this to `claude_desktop_config.json` and restart Claude:

```json
{
  "mcpServers": {
    "creativevault": {
      "command": "node",
      "args": ["/full/path/to/creativevault/packages/mcp/dist/creativevault-mcp.js"]
    }
  }
}
```

If Claude cannot find `node`, put its full path in `command` (`which node` prints it). If your library is in iCloud Drive, macOS may ask the first time to let Claude read it: allow it.

**Claude Code.**

```bash
claude mcp add creativevault -- node /full/path/to/creativevault/packages/mcp/dist/creativevault-mcp.js
```

**Cursor.** The same `mcpServers` block as Claude desktop, in `~/.cursor/mcp.json`.

**Library folder.** The server reads the folder you picked in the app's setup, from the app's `config.json` in `~/Library/Application Support/CreativeVault`, else the default, iCloud Drive › CreativeVault. To read another folder, add `"--library", "/path/to/that/folder"` after the script path, or set `CREATIVEVAULT_LIBRARY`.

## Use it

Ask in plain words, for example: "Use my Inspiration space as references for this landing page." The AI lists the spaces, then reads the one you named.

## Tools

| Tool | What it gives the AI |
|---|---|
| `list_spaces` | The spaces, with how many saves each has |
| `get_space(space, offset?, limit?, code?, pictures?)` | A whole space. The first call starts with what the space shares: its palette, fonts, easings, durations and sites. Then each save with its Copy for AI text (HTML and CSS cut to 12,000 characters each), its size, motion, colour roles and font use, its folder, and one picture. 8 saves per call; the AI calls again with the offset it is given until it has seen them all |
| `get_save(id)` | One save in full, with up to 4 pictures |
| `search_saves(query, kind?, space?, site?)` | Saves whose title, note, address, fonts or colours have the words |
| `list_sites` | The websites saves come from, one per main site |

Pictures larger than 3.5 MB are left out, since AI apps refuse them; their folder is still named, so an agent with file access (Claude Code, Cursor) can open every file itself.

## Develop

```bash
npm run typecheck
npm test
npm run build
```

The tools are in `src/tools.ts`, apart from the server in `src/index.ts`, so the tests call them on a library made in a temporary folder. The text of each save comes from `copyForAI` in `packages/core`, the same text the app's Copy for AI makes.
