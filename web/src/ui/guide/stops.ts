// The stops of "Show me around", in parts: every thing the app can do, in
// plain words, each shown on the real page. This file is the only place to
// edit when the app gains a feature: add a stop to the part it belongs to.
//
// A stop says what the page should look like (its Scene, set by scene.ts) and
// which part of it to light. A stop whose part is not on the page still shows
// its words. Verses and example words were chosen so that each part appears.
//
// Commentary stays closed here as everywhere: until the reader has finished
// the commentary notice, a stop about people's notes lights the button under
// the verse and never opens the notes (scene.ts, `extra`).

import { COUNTS } from '../../data/insights';
import { DEPTH_INFO } from '../../depth';
import * as S from '../../state';
import type { Scene } from './scene';

export interface Stop {
  id: string;
  title: string;
  body: string;
  scene?: Scene;
  /** What to light, the first of these that is on the page and drawn. */
  light?: string[];
  /** A place to go on to, opened in a new tab. */
  link?: { href: string; label: string };
}

export interface Part {
  id: string;
  name: string;
  /** What the part covers, for the list of parts. */
  about: string;
  stops: Stop[];
}

/** The button for an extra under the open verse, or its panel once open. */
const extra = (id: string) => ['.xt-panel', `.reader .xt-verse [data-x="${id}"]`, '.reader .verse.sel'];

export function buildParts(): Part[] {
  const tap = S.TAP;
  const base = import.meta.env.BASE_URL;
  /** On smaller screens some settings sit in the "..." menu. */
  const inMenu = typeof matchMedia === 'function' && matchMedia('(max-width: 1279px)').matches;

  const parts: Part[] = [
    {
      id: 'basics',
      name: 'The basics',
      about: 'The map, a verse, its links, going deeper, search',
      stops: [
        {
          id: 'map',
          title: 'Every link on one map',
          body: `The books run along the bottom, from Genesis on the left to Revelation on the right. Each arc joins two linked passages. ${tap} the map to open the verse there.`,
          light: ['.map'],
        },
        {
          id: 'verse',
          title: 'Open any verse',
          body: `${tap} a verse in the text to open it. Its own links light up on the map, and buttons under it show what else there is to see.`,
          light: ['.reader .verse.sel'],
        },
        {
          id: 'links',
          title: 'What a verse is linked to',
          body: `This panel lists the passages the verse is linked to, strongest first. ${tap} one to go there.`,
          scene: { pane: 'study' },
          light: ['.study'],
        },
        {
          id: 'depth',
          title: 'Go deeper when you want',
          body: `You start at Simple. ${DEPTH_INFO.study.about} ${DEPTH_INFO.deep.about} You can switch back at any time.`,
          light: ['.depthseg'],
        },
        {
          id: 'search',
          title: 'Find a verse or a word',
          body: `Type a reference like John 3:16, or a few words you remember in any translation. Typing mistakes are fine. A Hebrew or Greek word works too, even by its sound, like “shalom”.${S.TOUCH ? '' : ' Press / to search from anywhere.'}`,
          light: ['.searchbox'],
        },
        {
          id: 'enough',
          title: 'That is enough to start',
          body: 'You can begin reading now, or keep going to see everything else the app can do. Either way, this button brings you back here whenever you like.',
          light: ['.topbar .guidebtn', '.optsbtn'],
        },
      ],
    },
    {
      id: 'map',
      name: 'More on the map',
      about: 'Following an arc, colors, zooming in, hiding it',
      stops: [
        {
          id: 'arcs',
          title: 'Follow an arc',
          body: `With a verse open, its arcs stand out. ${S.TOUCH ? 'Tap an arc to go to the verse at its other end.' : 'Point at an arc to read the verse at its other end, and click to go there.'}`,
          scene: { verse: 'John.3.14' },
          light: ['.map'],
        },
        {
          id: 'kinds',
          title: 'What the colored arcs mean',
          body: 'Some links are special. Green joins a prophecy to its fulfilment, pink joins a quotation to the words it quotes, and blue joins two tellings of the same event.',
          scene: { verse: 'Isa.7.14' },
          light: ['.map'],
        },
        {
          id: 'zoom',
          title: 'Zoom in to chapters and verses',
          body: `${S.TOUCH ? 'Pinch' : 'Scroll'} to come closer and drag to move along. Here the map is close on one stretch of the Bible. Reset goes back to the whole Bible, and Clear puts out the lit links.`,
          scene: { zoom: 14 },
          light: ['.map'],
        },
        {
          id: 'hide',
          title: 'Hide the map to read',
          body: 'This button puts the map away and gives the text the whole screen. The same button brings it back.',
          light: ['.maptoggle'],
        },
      ],
    },
    {
      id: 'reading',
      name: 'Reading',
      about: 'Chapters, translations, learning by heart, your own notes and highlights',
      stops: [
        {
          id: 'chapter',
          title: 'Move through the Bible',
          body: `Prev and Next turn the chapters.${S.TOUCH ? '' : ' The J and K keys step from verse to verse.'} Poetry is set out in its own lines, as the translators laid it out.`,
          scene: { verse: 'Ps.23.1' },
          light: ['.reader .readhead'],
        },
        {
          id: 'marks',
          title: 'The small marks after a verse',
          body: `The number says how many passages link to the verse. ${tap} it to see them. “Layers” means there are notes on what the passage means, which you will meet in the next part.`,
          light: ['.reader .verse.sel .xcs', '.reader .verse.sel'],
        },
        {
          id: 'when',
          title: 'When it happened',
          body: 'At the end of a chapter, a line says when its events took place and when it was written, with the sources behind each date.',
          scene: { verse: 'Exod.14.21' },
          light: ['.reader .tp-when', '.reader .copyright'],
        },
        {
          id: 'memorize',
          title: 'Learn a verse by heart',
          body: `${tap} Memorize under an open verse. A few words are hidden, then more, until you can say it all. Hear it reads it to you, and Say it lights up each word as you speak. For several verses as one, ${tap.toLowerCase()} Add more verses, then the last one you want. It comes back the next day, a few days later, a week later, then once a month.`,
          scene: { verse: 'John.3.16' },
          light: ['.reader [data-mine="memorize"]', '.reader .verse.sel'],
        },
        {
          id: 'own-notes',
          title: 'Write your own notes',
          body: `${tap} Add a note to write down what you see in a verse. A small pencil then marks it in the text. ${inMenu ? 'The “...” menu' : 'A pencil at the top'} lists your notes and the verses you are memorizing. They are kept only in this browser.`,
          scene: { verse: 'John.3.16' },
          light: ['.reader [data-mine="note"]', '.reader .verse.sel'],
        },
        {
          id: 'highlight',
          title: 'Highlight in any color',
          body: `${tap} Highlight and pick a color, or mix one of your own. ${tap} the same color again to take it away. Your highlights are listed beside your notes.`,
          scene: { verse: 'John.3.16' },
          light: ['.reader [data-mine="highlight"]', '.reader .verse.sel'],
        },
        {
          id: 'translation',
          title: 'Choose a translation',
          body: 'Read the Berean Standard Bible, or switch to another translation here. The map and the links stay as they are.',
          scene: { menu: true },
          light: ['.trseg'],
        },
      ],
    },
    {
      id: 'under',
      name: 'Under an open verse',
      about: 'Quotations, prophecy, parallels, places, layers of meaning',
      stops: [
        {
          id: 'quotes',
          title: 'Where the Bible quotes itself',
          body: 'When one verse quotes another, a line says so. It opens both passages together, with the words they share marked.',
          scene: { verse: 'Isa.53.5', extra: 'quotes' },
          light: extra('quotes'),
        },
        {
          id: 'prophecies',
          title: 'Prophecy and fulfilment',
          body: 'Here is a promise in the Old Testament and the place where the New Testament says it was fulfilled.',
          scene: { verse: 'Isa.7.14', extra: 'prophecies' },
          light: extra('prophecies'),
        },
        {
          id: 'parallels',
          title: 'The same event, told more than once',
          body: 'The Gospels often tell one event from different sides. This lines the tellings up so you can read them together.',
          scene: { verse: 'Mark.2.3', extra: 'parallels' },
          light: extra('parallels'),
        },
        {
          id: 'places',
          title: 'Places on a real map',
          body: 'When a verse names a place, open it on a map of the Bible lands and see what else happened there.',
          scene: { verse: 'Matt.2.1', extra: 'real-map' },
          light: extra('real-map'),
        },
        {
          id: 'aramaic',
          title: 'Words kept in Aramaic',
          body: 'In a few places the Bible keeps the very words that were spoken, such as what Jesus said to a little girl. This shows them and what they mean.',
          scene: { verse: 'Mark.5.41', extra: 'aramaic' },
          light: extra('aramaic'),
        },
        {
          id: 'wordplay',
          title: 'Plays on words, and names',
          body: 'Hebrew and Greek often play on words in ways English cannot show. A button marks the verses where they do, and where a name carries a meaning.',
          scene: { verse: 'Gen.2.7', extra: 'wordplay' },
          light: extra('wordplay'),
        },
        {
          id: 'layers',
          title: 'Layers of meaning',
          body: 'Many passages say more than one thing at once. These notes show how, and name the Christian writers who point it out.',
          scene: { verse: 'John.3.14', pane: 'study' },
          light: ['.study .layers', '.study'],
        },
        {
          id: 'commentary',
          title: 'God’s Word first, then people’s words',
          body: 'Notes written by people stay closed until you ask for them. The first time, two short pages explain that commentary is not God’s Word. After that, notes open right away.',
          scene: { verse: 'John.3.14', pane: 'study' },
          light: ['.study .layers', '.study'],
        },
      ],
    },
    {
      id: 'themes',
      name: 'Themes and guided tours',
      about: 'One idea followed from Genesis to Revelation',
      stops: [
        {
          id: 'themes',
          title: 'Themes',
          body: 'The Themes tab follows one idea through the whole Bible. It starts with the themes in the verse you have open, then offers others to try, and the full list.',
          scene: { verse: 'Gen.22.8', tab: 'themes', pane: 'study' },
          light: ['.study'],
        },
        {
          id: 'theme',
          title: 'Follow one theme',
          body: 'Here is the Lamb. The map lights its thread, and the steps take you from verse to verse. Each theme follows real Hebrew and Greek words, so you can check every one.',
          scene: { verse: 'John.1.29', theme: 'lamb', tab: 'themes', pane: 'study' },
          light: ['.study .tj-journey', '.study'],
        },
        {
          id: 'tour',
          title: 'Take a guided tour',
          body: 'A guided tour is a walk through chosen verses. This bar moves you along. Tours start from the welcome card, or from a verse that is on one.',
          scene: { tour: true },
          light: ['.reader .tourbar', '.reader'],
        },
      ],
    },
    {
      id: 'study',
      name: 'Study',
      about: 'Hebrew and Greek, word studies, paths, the wheel, study notes',
      stops: [
        {
          id: 'original',
          title: 'The Hebrew and Greek',
          body: `At Study, each verse shows the words it was first written in. ${tap} any of them to study it. You do not need to know the alphabet.`,
          scene: { depth: 'study', verse: 'John.3.16' },
          light: ['.reader .verse.sel'],
        },
        {
          id: 'interlinear',
          title: 'Word by word',
          body: 'This sets how each word sounds and what it means underneath it. Color pairs then shows which English words came from which Greek or Hebrew word.',
          scene: { depth: 'study', verse: 'John.3.16', inter: true },
          light: ['.reader .verse.sel'],
        },
        {
          id: 'side',
          title: 'Two translations side by side',
          body: 'These buttons sit above the text at Study. Side by side puts two translations next to each other, verse by verse.',
          scene: { depth: 'study', verse: 'John.3.16', inter: true },
          light: ['.reader .toggles'],
        },
        {
          id: 'readings',
          title: 'Two readings side by side',
          body: 'Some old copies and translations word a verse differently. Where the footnotes say so, this shows both wordings together and names the texts that have each.',
          scene: { depth: 'study', verse: 'Matt.5.22', extra: 'readings' },
          light: extra('readings'),
        },
        {
          id: 'word',
          title: 'Study one word',
          body: 'This is the word for “loved” in John 3:16: how it sounds, what it means here, its grammar, and how often the Bible uses it.',
          scene: { depth: 'study', verse: 'John.3.16', word: 'G0025', tab: 'word', pane: 'study' },
          light: ['.study'],
        },
        {
          id: 'world',
          title: 'The word in its own world',
          body: 'How people used the word outside the Bible, and what it called to mind in daily life then.',
          scene: { depth: 'study', verse: 'John.3.16', word: 'G0025', tab: 'word', pane: 'study' },
          light: ['.study .ww', '.study'],
        },
        {
          id: 'forms',
          title: 'Every form and its family',
          body: 'Below that come each form the word takes and the words that grew from the same root. Any of them can light up its verses on the map.',
          scene: { depth: 'study', verse: 'John.3.16', word: 'G0025', tab: 'word', pane: 'study', press: '.study .seeforms' },
          light: ['.study .forms', '.study .kin', '.study'],
        },
        {
          id: 'echoes',
          title: 'Verses that sound alike',
          body: 'This finds verses that share several of the same rare words with this one, even where nobody has linked them. Every place the word appears is listed under it.',
          scene: { depth: 'study', verse: 'John.3.16', word: 'G0025', tab: 'word', pane: 'study' },
          light: ['.study .ws-echoes', '.study'],
        },
        {
          id: 'shared',
          title: 'Why two verses are linked',
          body: 'At Study, the list of links also shows the words two verses share and how many readers voted for the link. You can also light everything within two steps of the verse.',
          scene: { depth: 'study', verse: 'Isa.53.5', pane: 'study' },
          light: ['.study .refrow:has(.why)', '.study .refrow', '.study'],
        },
        {
          id: 'people',
          title: 'The people in a verse',
          body: 'See who a verse names, their family, and every other verse that names them.',
          scene: { depth: 'study', verse: 'Gen.22.9', extra: 'people' },
          light: extra('people'),
        },
        {
          id: 'journeys',
          title: 'Follow a journey',
          body: 'Walk with Abraham, the Exodus, Jesus or Paul on the map of the Bible lands, stop by stop, with the verse for each. A verse that is a stop says so.',
          scene: { depth: 'study', verse: 'Acts.13.6', extra: 'journeys' },
          light: extra('journeys'),
        },
        {
          id: 'paths',
          title: 'Paths between two verses',
          body: 'Choose any two verses, and the app finds up to three roads of links that join them. Here is one from the lamb God provides to John the Baptist’s words.',
          scene: { depth: 'study', tab: 'paths', pane: 'study', press: '.roads-try .chip:nth-of-type(2)' },
          light: ['.study'],
        },
        {
          id: 'hubs',
          title: 'The most connected verses',
          body: 'Top verses lists the verses that the rest of the Bible leans on most. It is a good place to look around when you are not sure where to start.',
          scene: { depth: 'study', tab: 'hubs', pane: 'study' },
          light: ['.study'],
        },
        {
          id: 'wheel',
          title: 'The Bible as a wheel',
          body: `Arcs and Wheel are two ways to draw the map. The wheel shows which books speak to each other most. ${tap} a band or a book to see more.`,
          scene: { depth: 'study', wheel: true },
          light: ['.map'],
        },
        {
          id: 'amount',
          title: 'How many links to draw',
          body: 'Show only the strongest links, or let more in. Chapters you have had open for half a minute are counted here too, and glow along the foot of the map. That is kept only in your browser.',
          scene: { depth: 'study' },
          light: ['.map .votes', '.map .hud', '.map'],
        },
        {
          id: 'notes',
          title: 'Study notes',
          body: 'Short notes on a verse and the passage around it, from an open study Bible. Like all commentary, they open after the notice.',
          scene: { depth: 'study', verse: 'John.3.16', extra: 'notes' },
          light: extra('notes'),
        },
        {
          id: 'often',
          title: 'Questions people often ask',
          body: 'Some verses raise a question, such as how Judas died. Often asked gives a plain answer with the verses beside it.',
          scene: { depth: 'study', verse: 'Matt.27.5', extra: 'hard-verses' },
          light: extra('hard-verses'),
        },
        {
          id: 'customs',
          title: 'Life in Bible times',
          body: 'Customs that people knew then and we may not, explained by a writer who collected them in 1874.',
          scene: { depth: 'study', verse: 'Matt.2.1', extra: 'customs' },
          light: extra('customs'),
        },
        {
          id: 'dictionary',
          title: 'Old Bible dictionaries',
          body: 'Entries from Easton’s and Smith’s Bible dictionaries that mention the verse. You can also read either dictionary from start to end.',
          scene: { depth: 'study', verse: 'Exod.16.13', extra: 'dictionary' },
          light: extra('dictionary'),
        },
      ],
    },
    {
      id: 'deep',
      name: 'Deep',
      about: 'How a verse is written and built, manuscripts, Christian writers, sources',
      stops: [
        {
          id: 'deep-verse',
          title: 'A verse at Deep',
          body: 'Deep opens everything there is on a verse. The buttons come in rows: what is in the Bible, what is in the words, and what writers have said.',
          scene: { depth: 'deep', verse: 'John.1.1' },
          light: ['.reader .verse.sel'],
        },
        {
          id: 'figures',
          title: 'How it is written',
          body: 'Lines that answer each other, pictures and figures of speech, each named by a Christian writer in their own words.',
          scene: { depth: 'deep', verse: 'Isa.6.10', extra: 'figures' },
          light: extra('figures'),
        },
        {
          id: 'seen',
          title: 'Seen in the words',
          body: 'More figures of speech that you can see for yourself, with the words that show each one marked in the verse.',
          scene: { depth: 'deep', verse: 'John.3.16', extra: 'seen' },
          light: extra('seen'),
        },
        {
          id: 'structure',
          title: 'How a passage is built',
          body: 'Some passages open and close with the same words, or fold back on themselves like a mirror. This draws the shape.',
          scene: { depth: 'deep', verse: 'Ps.8.1', extra: 'structure' },
          light: extra('structure'),
        },
        {
          id: 'patterns',
          title: 'Patterns',
          body: 'Small details in one book that another book explains, a key word that keeps coming back, and scenes that happen again to different people.',
          scene: { depth: 'deep', verse: 'Matt.14.2', extra: 'patterns' },
          light: extra('patterns'),
        },
        {
          id: 'grammar',
          title: 'Why this word, in this form',
          body: 'Word choice explains in plain words what the grammar shows, such as a verb said twice or a “therefore” and what it looks back to.',
          scene: { depth: 'deep', verse: 'Rom.12.1', extra: 'grammar' },
          light: extra('grammar'),
        },
        {
          id: 'peshitta',
          title: 'An early Syriac translation',
          body: 'New Testament verses can be read beside the Peshitta, an early translation from the Greek into a language close to the one Jesus spoke. It is a later translation, not his own words.',
          scene: { depth: 'deep', verse: 'Matt.6.9', extra: 'peshitta' },
          light: extra('peshitta'),
        },
        {
          id: 'editions',
          title: 'Where the old copies differ',
          body: 'Words from other editions adds words found only in some Greek editions or Hebrew manuscripts. A word study then says which copies have them.',
          scene: { depth: 'deep', verse: 'Matt.6.13', editions: true },
          light: ['.reader .verse.sel'],
        },
        {
          id: 'voices',
          title: 'Christian writers',
          body: 'What writers such as the Church Fathers, Luther, Calvin, Matthew Henry and John Wesley wrote about the verse, in their own words.',
          scene: { depth: 'deep', verse: 'John.3.16', extra: 'voices' },
          light: extra('voices'),
        },
        {
          id: 'numbers',
          title: 'Every link, even the weak ones',
          body: 'At Deep, the list shows the numbers behind each link and lets you open the ones readers doubted, so nothing is hidden from you.',
          scene: { depth: 'deep', verse: 'Isa.53.5', pane: 'study' },
          light: ['.study .btn.more', '.study .refrow', '.study'],
        },
        {
          id: 'colors',
          title: 'Change what the colors mean',
          body: 'Color the arcs by where they start, by how far they reach, or by the kind of book.',
          scene: { depth: 'deep' },
          light: ['.map .colors', '.map'],
        },
        {
          id: 'sources',
          title: 'Where everything comes from',
          body: 'The Sources shelf lists every work the app uses: what it is, who made it, when, and where to read it yourself.',
          scene: { depth: 'deep', tab: 'sources', pane: 'study' },
          light: ['.study'],
        },
      ],
    },
    {
      id: 'more',
      name: 'Good to know',
      about: 'The star page, sharing, your own audio, Insights, light and dark, finding your way back',
      stops: [
        {
          id: 'sky',
          title: 'Every verse a star',
          body: 'There is a second page where every verse is a star in a sky you can turn and fly through. People, places, themes, events and words shine among the verses, and you can follow a story or find what joins any two of them.',
          link: { href: `${base}sky/`, label: 'Open the star page in a new tab' },
        },
        {
          id: 'panelnav',
          title: 'Back, Forward and Full page',
          body: `The panel beside the text remembers where you have been. Back and Forward retrace your steps, and Full page gives it the whole screen.`,
          scene: { pane: 'study' },
          light: ['.study .panelnav'],
        },
        {
          id: 'share',
          title: 'Share a verse as a picture',
          body: 'This makes a picture of the open verse with its links in a night sky, ready to send or save.',
          scene: { menu: true },
          light: ['.sharebtn'],
        },
        {
          id: 'own-audio',
          title: 'Listen to your own recording',
          body: 'Add a recording of the Bible, even one you or a friend made, and listen beside the text. It stays on this device. If it comes with captions, the verse being read lights up.',
          scene: { menu: true },
          light: ['.oa-open'],
        },
        {
          id: 'insights',
          title: 'See your own reading',
          body: `Insights shows how long you have read and which verses you open most. That history stays in this browser, with no account.${COUNTS ? ' It also shows what everyone opens and presses most, and lets you choose not to be counted.' : ''}`,
          scene: { menu: true },
          light: ['.in-open'],
        },
        {
          id: 'address',
          title: 'Send someone the same view',
          body: 'The address in your browser always matches what you are looking at. Copy it, and whoever opens it sees the same verse, word, theme or path.',
          light: ['.reader .verse.sel'],
        },
        {
          id: 'theme-light',
          title: 'Light or dark',
          body: 'Follow your device, or keep the page light or dark.',
          scene: { menu: true },
          light: ['.topbar .themebtn'],
        },
        {
          id: 'offline',
          title: 'It works without a connection',
          body: 'Chapters you have opened before still open when you are offline. Your browser may also offer to install Bible Atlas as an app.',
        },
        {
          id: 'end',
          title: 'That is everything',
          body: `${inMenu ? '“Show me around”, in this menu,' : 'This button'} brings the tour back, and you can jump straight to any part. You will return to where you were, at the level you were using.`,
          light: ['.topbar .guidebtn', '.optsbtn'],
        },
      ],
    },
  ];
  if (!S.TOUCH)
    parts[parts.length - 1].stops.splice(-1, 0, {
      id: 'keys',
      title: 'Keys, if you like them',
      body: '/ opens search. J and K step through the verses. With the map in focus, the arrow keys move along it, + and - zoom, and 0 shows the whole Bible. Escape clears the map.',
    });
  return S.phone.peek() ? parts.map((p) => ({ ...p, stops: p.stops.flatMap(onPhone) })) : parts;
}

/** What a stop says and lights on a phone, where the page is laid out like the
 *  app (ui/phone), when that differs. null: a phone has no such thing. */
const ON_PHONE: Record<string, Partial<Stop> | null> = {
  map: {
    body: 'The books run down the screen, from Genesis at the top to Revelation at the bottom. Each arc joins two linked passages, and an open verse’s own links stand out.',
    scene: { pane: 'study' },
    light: ['.ph-map'],
  },
  verse: {
    body: 'Tap a verse in the text to open it. What there is to see shows under it, and the bar at the foot of the screen becomes the verse’s own.',
  },
  links: {
    body: 'Slide your thumb on this round button, or down the map, and the links light one by one. The card shows each verse and takes you there. List shows them all, strongest first.',
    scene: { pane: 'study' },
    light: ['.ph-pad', '.ph-card'],
  },
  enough: { body: 'You can begin reading now, or keep going to see everything else the app can do. Either way, “Show me around” in this menu brings you back here whenever you like.' },
  arcs: {
    title: 'One link at a time',
    body: 'The brightest arc is the link on this card. The arrows go to the next one or the one before, and the wide button opens it in the text, with a way back.',
    scene: { verse: 'John.3.14', pane: 'study' },
    light: ['.ph-card'],
  },
  kinds: { scene: { verse: 'Isa.7.14', pane: 'study' }, light: ['.ph-map'] },
  zoom: {
    body: 'Pinch the map to come closer. Here it is close on one stretch of the Bible. A button at the top goes back to the whole Bible.',
    scene: { zoom: 14, pane: 'study' },
    light: ['.ph-map'],
  },
  hide: null,
  chapter: {
    body: 'Tap the chapter’s name to choose any book and chapter. To turn the page, swipe left or right, or use the arrows in the bar when no verse is open. Poetry is set out in its own lines, as the translators laid it out.',
    light: ['.ph-title'],
  },
  marks: {
    title: 'The small mark after a verse',
    body: '“Layers” means there are notes on what the passage means, which you will meet in the next part. The bar below says how many links and writers the verse has.',
    scene: { verse: 'John.3.14' },
  },
  layers: { scene: { verse: 'John.3.14', pane: 'study', list: true } },
  commentary: { scene: { verse: 'John.3.14', pane: 'study', list: true } },
  themes: {
    body: 'Themes, in the bar when no verse is open and in the menu at the top, follows one idea through the whole Bible. It starts with the themes in the verse you have open, then offers others to try, and the full list.',
  },
  theme: { body: 'Here is the Lamb. The steps take you from verse to verse, and “See it on the map” shows its thread. Each theme follows real Hebrew and Greek words, so you can check every one.' },
  shared: { scene: { depth: 'study', verse: 'Isa.53.5', pane: 'study', list: true } },
  wheel: { body: 'Arcs and Wheel, in the menu at the top, are two ways to draw the map. The wheel shows which books speak to each other most. Tap a band or a book to see more.', scene: { depth: 'study', wheel: true, pane: 'study' } },
  amount: {
    body: 'This button shows only the strongest links, or lets more in. Chapters you have had open for half a minute glow along the edge of the map. That is kept only in your browser.',
    scene: { depth: 'study', pane: 'study', press: '.ph-tune[aria-expanded="false"]' },
    light: ['.ph-tunes .votes', '.ph-map'],
  },
  numbers: { scene: { depth: 'deep', verse: 'Isa.53.5', pane: 'study', list: true } },
  colors: { scene: { depth: 'deep', pane: 'study', press: '.ph-tune[aria-expanded="false"]' }, light: ['.ph-tunes .colors', '.ph-map'] },
  panelnav: {
    title: 'Back and Forward',
    body: 'Lists, themes and words remember where you have been. Back and Forward retrace your steps.',
    scene: { pane: 'study', list: true },
  },
  'theme-light': { light: ['.ph-menu .themebtn'] },
};

function onPhone(stop: Stop): Stop[] {
  const other = ON_PHONE[stop.id];
  return other === null ? [] : [{ ...stop, ...other }];
}
