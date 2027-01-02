// The MCP surface: read-only tools over the open data.

import { type CallToolResult, McpServer } from '@modelcontextprotocol/server';
import * as z from 'zod/v4';
import { Ask, type Bible } from './atlas';
import type { Sources } from './sources';
import { MAX_OVERVIEW, overview } from './overview';
import * as P from './pairs';
import * as T from './tools';
import * as W from './world';

export const VERSION = '0.3.0';

const INSTRUCTIONS = `Look things up in the Bible: its text, the links between its verses, its Hebrew, Aramaic and Greek words, its people, places and themes.

Where to start:
- A passage, and what there is to know about it: overview. It names the tool for each thing it finds.
- Only the text: verses. Add "context" to read around a verse.
- Words you half remember: search. A subject ("forgiveness"): topics, then themes.
- A person: people. A place: places. A route such as Paul's journeys: journeys.
- What a verse is linked to: cross_references. How two verses are linked: connections.
- Quoted, fulfilled or told again elsewhere: quotations_and_parallels.
- The original language: original_words for a verse, word_study for one word. Other wording in old copies: manuscript_differences.

Most tools take "within" to stay inside one part of the Bible, and "limit" for more or fewer results. An answer that was cut short says so.

The tools give the Bible's own words (the Berean Standard Bible unless you ask for another) and data about them. They hold no commentary and do not answer questions about what a verse means.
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

  /** For the tools that take a passage of any length. */
  const part = reference.describe('A Bible reference of any length: "Matthew 5", "Isaiah", "Old Testament" or "New Testament"');

  server.registerTool(
    'overview',
    {
      title: 'Overview of a passage',
      description: `Start here for a verse, passage or chapter: its text and, in a line each, its strongest links, quotations, parallel passages, people, places, themes, subjects and manuscript differences, with the tool that gives more of each. Up to ${MAX_OVERVIEW} verses.`,
      inputSchema: z.object({ reference }),
      annotations: READ_ONLY,
    },
    (q) => run(() => overview(b, s, q)),
  );

  server.registerTool(
    'verses',
    {
      title: 'Look up verses',
      description: `The text of a verse, a passage or a chapter in the Berean Standard Bible, or in the King James or American Standard Version. Up to ${T.MAX_VERSES} verses at a time.`,
      inputSchema: z.object({
        reference,
        context: z.number().int().min(0).max(20).default(0).describe('How many verses before and after to add'),
        translation: z.enum(['BSB', 'KJV', 'ASV']).default('BSB'),
      }),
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
    'connections',
    {
      title: 'How two verses are connected',
      description: 'Chains of cross-references that join two verses anywhere in the Bible, each step with its text and votes.',
      inputSchema: z.object({
        from: z.string().min(1).max(100).describe('One verse: "Genesis 3:15"'),
        to: z.string().min(1).max(100).describe('Another verse: "Revelation 12:9"'),
        min_votes: z.number().int().min(1).max(10000).default(5).describe('Only follow links with at least this many net votes'),
        limit: limit(5, 2).describe('How many separate chains to give'),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => P.connections(b, s, q)),
  );

  server.registerTool(
    'quotations_and_parallels',
    {
      title: 'Quotations, fulfilments and parallel passages',
      description:
        "For a passage, a book or a testament: where the New Testament quotes or echoes the Old, what the New Testament itself says was fulfilled, and the passages that tell the same event, song, list or law again (the same story in Matthew, Mark and Luke). A whole book can give a long answer: keep the limit small.",
      inputSchema: z.object({ reference: part, limit: limit(100, 15).describe('How many of each kind to show') }),
      annotations: READ_ONLY,
    },
    (q) => run(() => P.quotationsAndParallels(b, s, q)),
  );

  server.registerTool(
    'manuscript_differences',
    {
      title: 'Where old copies differ',
      description: "Where the old copies and translations (the Dead Sea Scrolls, the Septuagint, the Greek behind the KJV and others) read otherwise, add words or leave them out, from the BSB's footnotes. For a passage, a book or a testament.",
      inputSchema: z.object({ reference: part, limit: limit(100, 15).describe('How many footnotes to show') }),
      annotations: READ_ONLY,
    },
    (q) => run(() => P.manuscripts(b, s, q)),
  );

  server.registerTool(
    'people',
    {
      title: 'People of the Bible',
      description: "A person's family, the places they are tied to and the verses that name them; or, with only a reference, everyone a passage names. Many people share a name: add a reference to pick the one named there.",
      inputSchema: z.object({
        name: z.string().min(1).max(100).optional().describe('"Ruth", "Mary Magdalene", "James (Son of Zebedee)"'),
        reference: reference.optional(),
        within,
        limit: limit(100, 10, 0).describe('How many verses to show'),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => W.peopleTool(b, s, q)),
  );

  server.registerTool(
    'places',
    {
      title: 'Places of the Bible',
      description: 'Where a place was and how sure that is, its coordinates, the events and people there, and the verses that name it; or, with only a reference, every place a passage names.',
      inputSchema: z.object({
        name: z.string().min(1).max(100).optional().describe('"Bethlehem", "Antioch"'),
        reference: reference.optional(),
        within,
        limit: limit(100, 10, 0).describe('How many verses to show'),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => W.placesTool(b, s, q)),
  );

  server.registerTool(
    'journeys',
    {
      title: 'Journeys and guided tours',
      description: "Routes stop by stop with each verse and position (Abraham, the Exodus, David, Jesus, Paul's journeys), and short tours of verses to read in order (the Lamb, the Shepherd, Psalm 22 and the cross). With no name: the list.",
      inputSchema: z.object({ name: z.string().min(1).max(100).optional().describe('A title or a word of it: "Exodus", "first journey"') }),
      annotations: READ_ONLY,
    },
    (q) => run(() => W.journeysTool(b, s, q)),
  );

  server.registerTool(
    'original_words',
    {
      title: 'Original words of a verse',
      description: `A verse word by word in Hebrew, Aramaic or Greek: each word's sound, meaning, grammar, root and Strong's number, and the English words that translate it. Up to ${T.MAX_WORD_VERSES} verses at a time.`,
      inputSchema: z.object({ reference, syriac: z.boolean().default(false).describe('Also give a New Testament verse in Syriac, a dialect of Aramaic: a later translation') }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.originalWords(b, s, q)),
  );

  server.registerTool(
    'word_study',
    {
      title: 'Study one original word',
      description: "One Hebrew, Aramaic or Greek word: what Strong's dictionary (and for Greek, Abbott-Smith's) says of it, its forms, the words it comes from and that come from it, how often and where it is used, and the verses that use it.",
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
    'topics',
    {
      title: "Topics (Nave's Topical Bible)",
      description: 'Verses by subject, about 4,700 of them ("Forgiveness", "Marriage", "Prayer"), from an index made in 1896. With a reference: the subjects a passage is listed under.',
      inputSchema: z.object({
        topic: z.string().min(1).max(100).optional().describe('A subject'),
        reference: reference.optional(),
        within,
        limit: limit(100, 20, 0).describe('How many verses, or subjects, to show'),
      }),
      annotations: READ_ONLY,
    },
    (q) => run(() => T.topics(b, s, q)),
  );

  server.registerTool(
    'search',
    {
      title: 'Search the Bible text',
      description:
        'Find verses by their words, even half remembered, misspelled or in King James wording. It matches words, not ideas: it does not answer questions. For a reference use verses; for a Hebrew or Greek word use word_study; for a subject use topics.',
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
