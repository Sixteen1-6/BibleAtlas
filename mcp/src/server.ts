// The MCP surface: seven read-only tools over the open data.

import { type CallToolResult, McpServer } from '@modelcontextprotocol/server';
import * as z from 'zod/v4';
import { Ask, type Bible } from './atlas';
import type { Sources } from './sources';
import * as T from './tools';

const INSTRUCTIONS = `Look things up in the Bible: its verses, the links between them, the Hebrew, Aramaic and Greek words, and themes.
The tools give the Bible's own words (the Berean Standard Bible) and data about them. They hold no commentary and do not answer questions about what a verse means.
Quote verses exactly as given, whole, with their references, and keep anything you say yourself apart from them. Every answer ends with its sources: name them when you use it.`;

const READ_ONLY = { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false };

const reference = z.string().min(1).max(500).describe('A Bible reference: "John 3:16", "Psalm 23", "Matthew 5:3-12", or several: "John 3:16, 18; Romans 8:28"');
const within = z.string().min(1).max(500).optional().describe('Stay inside one part of the Bible: "Psalms", "Isaiah 40-66", "Old Testament" or "New Testament"');
const limit = (most: number, usual: number, least = 1) => z.number().int().min(least).max(most).default(usual);

export function createServer(b: Bible, s: Sources, version: string): McpServer {
  const server = new McpServer({ name: 'bible-atlas', title: 'Bible Atlas', version }, { instructions: INSTRUCTIONS });

  /** Runs a tool. A mistake the caller can put right comes back in plain words;
   *  anything else is logged here and never shown with its inner details. */
  const run = async (f: () => string | Promise<string>): Promise<CallToolResult> => {
    try {
      return { content: [{ type: 'text', text: await f() }] };
    } catch (e) {
      if (!(e instanceof Ask)) console.error(e);
      return { content: [{ type: 'text', text: e instanceof Ask ? e.message : 'Something went wrong in the Bible Atlas server. Its log says what.' }], isError: true };
    }
  };

  server.registerTool(
    'verses',
    {
      title: 'Look up verses',
      description: `The text of a verse, a passage or a chapter in the Berean Standard Bible. Up to ${T.MAX_VERSES} verses at a time.`,
      inputSchema: z.object({ reference }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.verses(b, s, q)),
  );

  server.registerTool(
    'cross_references',
    {
      title: 'Cross-references',
      description: 'The passages linked to a verse or passage, strongest first, with their text and how many readers voted for each link.',
      inputSchema: z.object({
        reference,
        within,
        min_votes: z.number().int().min(1).max(10000).default(1).describe('Only links with at least this many net votes. Links voted down are never given'),
        limit: limit(100, 20),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.crossReferences(b, s, q)),
  );

  server.registerTool(
    'original_words',
    {
      title: 'Original words of a verse',
      description: `A verse word by word in Hebrew, Aramaic or Greek: each word's sound, meaning, grammar, root and Strong's number, and the English words that translate it. Up to ${T.MAX_WORD_VERSES} verses at a time.`,
      inputSchema: z.object({ reference }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.originalWords(b, s, q)),
  );

  server.registerTool(
    'word_study',
    {
      title: 'Study one original word',
      description: "One Hebrew, Aramaic or Greek word: what Strong's dictionary (and for Greek, Abbott-Smith's) says of it, how often and where it is used, and the verses that use it.",
      inputSchema: z.object({
        word: z.string().min(2).max(100).describe('A Strong\'s number ("G0026", "H7225"), an English meaning ("love"), its sound ("agape") or its own letters (ἀγάπη)'),
        within,
        limit: limit(100, 10, 0).describe('How many verses to show'),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.wordStudy(b, s, q)),
  );

  server.registerTool(
    'themes',
    {
      title: 'Themes',
      description: 'With a reference: the themes in a verse. With a theme ("Lamb", "Light"): its words and verses. With neither: the list of all themes.',
      inputSchema: z.object({
        reference: reference.optional(),
        theme: z.string().min(1).max(100).optional().describe('A theme by name'),
        within,
        limit: limit(100, 20, 0).describe("How many of a theme's verses to show"),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.themes(b, s, q)),
  );

  server.registerTool(
    'search',
    {
      title: 'Search the Bible text',
      description:
        'Find verses by their words, even half remembered, misspelled or in King James wording. It matches words, not ideas: it does not answer questions. For a reference use verses; for a Hebrew or Greek word use word_study.',
      inputSchema: z.object({ query: z.string().min(1).max(300).describe('Words from the verse: "still small voice"'), within, limit: limit(50, 10) }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.search(b, s, q)),
  );

  server.registerTool(
    'sources',
    {
      title: 'Sources and licenses',
      description: 'Every work the other tools draw on: who made it, its license, how to credit it and the exact copy used.',
      inputSchema: z.object({}),
      annotations: READ_ONLY,
    },
    () => run(() => T.sources(b, s)),
  );

  return server;
}
