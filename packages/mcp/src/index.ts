// CreativeVault MCP server: lets an AI app read the library over stdio.
// Read only. The library is the folder given with --library, else
// CREATIVEVAULT_LIBRARY, else the folder picked in the app's setup, else the
// app's default iCloud Drive folder.

import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { SAVE_KINDS } from '@creativevault/core';
import { z } from 'zod';
import { DEFAULT_LIBRARY, Library, chosenLibrary } from './library';
import { LIMITS, getSave, getSpace, listSites, listSpaces, searchSaves, type Content } from './tools';

declare const __VERSION__: string;

function libraryPath(argv: string[]): string {
  const at = argv.indexOf('--library');
  if (at >= 0 && argv[at + 1]) return argv[at + 1]!;
  return process.env.CREATIVEVAULT_LIBRARY?.trim() || chosenLibrary() || DEFAULT_LIBRARY;
}

const library = new Library(libraryPath(process.argv.slice(2)));

const server = new McpServer(
  { name: 'creativevault', version: typeof __VERSION__ === 'string' ? __VERSION__ : '0.0.0' },
  {
    instructions:
      'CreativeVault is the user\'s library of saved website sections, images, motion, colours, fonts, prompts, code, boards and notes, grouped in spaces. ' +
      'To take inspiration from a whole space (a project\'s references), call list_spaces, then get_space, and keep calling get_space with the offset it gives until you have seen every save. ' +
      'Each save comes with its exact HTML, CSS, colours, fonts and motion timings as text, and its picture. Use get_save for the full code of one save.',
  },
);

const readOnly = { readOnlyHint: true, openWorldHint: false } as const;

/** Every tool answers from the library; a missing library gets one clear message instead. */
function run(fn: () => Content[]) {
  if (!library.exists()) {
    return {
      isError: true,
      content: [{ type: 'text' as const, text: `No CreativeVault library at ${library.root}. Finish the app's setup, or start the server with --library set to your library folder.` }],
    };
  }
  return { content: fn() };
}

server.registerTool(
  'list_spaces',
  { title: 'List spaces', description: 'The spaces (folders of saves) in the library, with how many saves each has.', annotations: readOnly },
  async () => run(() => listSpaces(library)),
);

server.registerTool(
  'list_sites',
  { title: 'List websites', description: 'The websites saves come from, one per main site (designnotes.substack.com counts as substack.com), with counts.', annotations: readOnly },
  async () => run(() => listSites(library)),
);

server.registerTool(
  'search_saves',
  {
    title: 'Search saves',
    description: 'Find saves by words in their title, note, address, fonts or colours. Returns titles, ids, spaces and sources; get_save gives the full save.',
    inputSchema: {
      query: z.string().describe('Words to find. Empty lists every save that passes the filters.'),
      kind: z.enum(SAVE_KINDS).optional().describe('Only this kind of save.'),
      space: z.string().optional().describe('Only this space, by name or folder.'),
      site: z.string().optional().describe('Only saves from this website (its main site).'),
      limit: z.number().int().min(1).max(100).optional().describe(`How many to list. Default ${LIMITS.search}.`),
    },
    annotations: readOnly,
  },
  async (input) => run(() => searchSaves(library, input)),
);

server.registerTool(
  'get_save',
  {
    title: 'Get a save',
    description: 'One save in full: its Copy for AI text (HTML and CSS, prompt, code or note), colours, fonts, motion, size, file paths, and up to 4 pictures.',
    inputSchema: { id: z.string().describe('The save id, from search_saves or get_space.') },
    annotations: readOnly,
  },
  async ({ id }) => run(() => getSave(library, id)),
);

server.registerTool(
  'get_space',
  {
    title: 'Get a whole space',
    description:
      'Everything in one space, to take inspiration from all of it at once. The first call starts with what the space shares (palette, fonts, easings, durations, sites), ' +
      `then each save with its text and picture, ${LIMITS.page} saves per call. Call again with the offset it gives until every save is seen.`,
    inputSchema: {
      space: z.string().describe('The space name or folder, from list_spaces.'),
      offset: z.number().int().min(0).optional().describe('Where to start, from the previous call. Default 0.'),
      limit: z.number().int().min(1).max(LIMITS.pageMax).optional().describe(`Saves per call. Default ${LIMITS.page}.`),
      code: z.boolean().optional().describe(`Include HTML and CSS, each cut to ${LIMITS.spaceCode} characters. Default true.`),
      pictures: z.boolean().optional().describe('Include one picture per save. Default true.'),
    },
    annotations: readOnly,
  },
  async (input) => run(() => getSpace(library, input)),
);

await server.connect(new StdioServerTransport());
