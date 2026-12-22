// The reader's own recordings of the Bible: files they add from their device,
// kept in this browser (IndexedDB) and played here. Nothing in this file talks
// to the network, and no recording ships with the site: what a reader adds
// never leaves their device.
//
// What it reads:
// - Audio named by book and chapter: "John 3.mp3", "43 John/John 03.m4a",
//   "1Cor 13.m4a", or "03.mp3" in a folder or zip named for the book.
// - Its words, as captions with the same name: "John 3.vtt" or "John 3.srt".
//   A cue named for its verse ("3:16" on the line above its time) lights that
//   verse in the chapter as it is read.
// - A picture: "cover.jpg" beside the audio, or one named for a book.
// - A zip of any of these. A zip is read a file at a time, never whole.

import type { Atlas } from './atlas';

/** One thing said: from, to (seconds), the words, and the verse they are in when the file says. */
export type Line = [from: number, to: number, text: string, verse?: number];

/** A chapter kept on this device. */
export interface Kept {
  book: number;
  chapter: number;
  bytes: number;
  words: boolean;
}

export interface Added {
  chapters: number;
  words: number;
  covers: number;
  /** Files that looked like audio or words but could not be used. */
  skipped: string[];
}

/** A failure with words for the reader. */
export class OwnAudioError extends Error {}

export const keyOf = (book: number, chapter: number) => `${book}.${chapter}`;

// ------------------------------------------------------------ names

const AUDIO: Record<string, string> = {
  mp3: 'audio/mpeg',
  m4a: 'audio/mp4',
  m4b: 'audio/mp4',
  mp4: 'audio/mp4',
  aac: 'audio/aac',
  wav: 'audio/wav',
  flac: 'audio/flac',
  ogg: 'audio/ogg',
  oga: 'audio/ogg',
  opus: 'audio/ogg',
};
const PICTURE: Record<string, string> = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };
const WORDS = new Set(['vtt', 'srt']);

/** Other names people give a book, by its OSIS code. */
const ALSO: Record<string, string[]> = {
  Ps: ['psalm'],
  Song: ['song of songs', 'canticles'],
  Acts: ['acts of the apostles'],
  Rev: ['revelations'],
  Phlm: ['philem'],
};

const base = (path: string) => path.slice(path.lastIndexOf('/') + 1);
const extension = (path: string) => /\.([a-z0-9]+)$/i.exec(base(path))?.[1].toLowerCase() ?? '';
const plain = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .replace(/(^| )(first|1st|i) (?=[a-z])/, '$11 ')
    .replace(/(^| )(second|2nd|ii) (?=[a-z])/, '$12 ')
    .replace(/(^| )(third|3rd|iii) (?=[a-z])/, '$13 ')
    .trim();

/** Every name of every book, longest first, so "1 John" is met before "John". */
function namesOf(a: Atlas): { name: RegExp; book: number }[] {
  const all: { text: string; book: number }[] = [];
  a.books.forEach((b, book) => {
    for (const n of [b.name, b.osis, ...(ALSO[b.osis] ?? [])]) all.push({ text: plain(n.replace(/^(\d)(?=\S)/, '$1 ')), book });
  });
  all.sort((x, y) => y.text.length - x.text.length);
  return all.map(({ text, book }) => ({ name: new RegExp(`(?:^|[^a-z0-9])${text.replace(/^(\d) /, '$1 ?')}(?![a-z])`), book }));
}

/** Which book and chapter a file is, from its name, then its folder, then the zip it came in. */
export function placer(a: Atlas): (path: string, zip?: string) => { book: number; chapter: number } | null {
  const names = namesOf(a);
  const find = (s: string) => {
    const text = plain(s);
    for (const { name, book } of names) {
      const m = name.exec(text);
      if (m) return { book, rest: text.slice(m.index + m[0].length) };
    }
    return null;
  };
  return (path, zip) => {
    const stem = base(path).replace(/\.[a-z0-9]+$/i, '');
    let hit = find(stem);
    if (!hit) {
      // "03.mp3" or "Chapter 3.mp3": the folder or the zip says which book.
      const only = /^(?:chapter |chap |ch |track )?(\d{1,3})$/.exec(plain(stem));
      if (!only) return null;
      const around = [...path.split('/').slice(0, -1).reverse(), ...(zip ? [zip.replace(/\.zip$/i, '')] : [])];
      for (const place of around) {
        const f = find(place);
        if (f) {
          hit = { book: f.book, rest: only[1] };
          break;
        }
      }
      if (!hit) return null;
    }
    const chapters = a.books[hit.book].chapters.length;
    const n = /\d{1,3}/.exec(hit.rest);
    const chapter = n ? Number(n[0]) : chapters === 1 ? 1 : 0;
    return chapter >= 1 && chapter <= chapters ? { book: hit.book, chapter } : null;
  };
}

/** The book a picture is named for, "all" for a cover of whatever it came with, or null. */
function pictureOf(a: Atlas, path: string): number | 'all' | null {
  const text = plain(base(path).replace(/\.[a-z0-9]+$/i, ''));
  if (/^(cover|folder|front|album|artwork|art)( art)?$/.test(text)) return 'all';
  for (const { name, book } of namesOf(a)) if (name.exec(text)) return book;
  return null;
}

// ------------------------------------------------------------ captions

const TIME = /(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})/;
/** "3:16", or "3:16.2" for a verse's second line. A bare number is only a count. */
const VERSE = /^\s*\d+:(\d{1,3})(?:\.\d+)?\s*$/;
const ENTITY: Record<string, string> = { amp: '&', lt: '<', gt: '>', nbsp: ' ', quot: '"', '#39': "'" };

function seconds(s: string): number | null {
  const m = TIME.exec(s);
  return m ? Number(m[1] ?? 0) * 3600 + Number(m[2]) * 60 + Number(m[3]) + Number(m[4].padEnd(3, '0')) / 1000 : null;
}

/** The lines of a WebVTT or SubRip file, in the order they are said. */
export function captions(text: string): Line[] {
  const out: Line[] = [];
  const rows = text.replace(/^\uFEFF/, '').split(/\r\n|\r|\n/);
  for (let i = 0; i < rows.length; i++) {
    const arrow = rows[i].indexOf('-->');
    if (arrow < 0) continue;
    const from = seconds(rows[i].slice(0, arrow));
    const to = seconds(rows[i].slice(arrow + 3));
    const verse = VERSE.exec(rows[i - 1] ?? '');
    const said: string[] = [];
    while (i + 1 < rows.length && rows[i + 1].trim()) said.push(rows[++i].trim());
    const words = said
      .join(' ')
      .replace(/<[^>]*>/g, '')
      .replace(/&(amp|lt|gt|nbsp|quot|#39);/g, (_, e: string) => ENTITY[e])
      .replace(/\s+/g, ' ')
      .trim();
    if (from !== null && to !== null && to >= from && words) out.push(verse ? [from, to, words, Number(verse[1])] : [from, to, words]);
  }
  return out.sort((x, y) => x[0] - y[0]);
}

// ------------------------------------------------------------ zips

interface Item {
  path: string;
  /** The zip it came in, or ''. */
  zip: string;
  size: number;
  /** The file itself, read only when asked for. */
  open: (type: string) => Promise<Blob>;
}

const read = async (b: Blob) => new DataView(await b.arrayBuffer());

/** What a zip holds, from the list at its end. Files stored as they are (audio
 *  gains nothing from squeezing) are later cut straight out of it. */
async function unzip(file: File): Promise<Item[]> {
  const broken = new OwnAudioError(`${file.name} could not be read as a zip.`);
  const tailAt = Math.max(0, file.size - 65557);
  const tail = await read(file.slice(tailAt));
  let end = tail.byteLength - 22;
  while (end >= 0 && tail.getUint32(end, true) !== 0x06054b50) end--;
  if (end < 0) throw broken;
  const count = tail.getUint16(end + 10, true);
  const size = tail.getUint32(end + 12, true);
  const at = tail.getUint32(end + 16, true);
  if (at === 0xffffffff || size === 0xffffffff || count === 0xffff) throw new OwnAudioError(`${file.name} is over 4 GB. Add it as smaller zips, one for each book.`);
  const list = await read(file.slice(at, at + size));
  const text = new TextDecoder();
  const out: Item[] = [];
  for (let p = 0, i = 0; i < count; i++) {
    if (p + 46 > list.byteLength || list.getUint32(p, true) !== 0x02014b50) throw broken;
    const locked = list.getUint16(p + 8, true) & 1;
    const method = list.getUint16(p + 10, true);
    const packed = list.getUint32(p + 20, true);
    const real = list.getUint32(p + 24, true);
    const nameLen = list.getUint16(p + 28, true);
    const local = list.getUint32(p + 42, true);
    const path = text.decode(new Uint8Array(list.buffer, p + 46, nameLen));
    p += 46 + nameLen + list.getUint16(p + 30, true) + list.getUint16(p + 32, true);
    if (locked || path.endsWith('/') || (method !== 0 && method !== 8)) continue;
    out.push({
      path,
      zip: file.name,
      size: real,
      open: async (type) => {
        const head = await read(file.slice(local, local + 30));
        if (head.byteLength < 30 || head.getUint32(0, true) !== 0x04034b50) throw broken;
        const from = local + 30 + head.getUint16(26, true) + head.getUint16(28, true);
        const part = file.slice(from, from + packed, type);
        if (method === 0) return part;
        const whole = await new Response(part.stream().pipeThrough(new DecompressionStream('deflate-raw'))).blob();
        return new Blob([whole], { type });
      },
    });
  }
  return out;
}

// ------------------------------------------------------------ the store

const NAME = 'atlas-own-audio';
const STORES = ['audio', 'words', 'covers', 'list'] as const;
type Store = (typeof STORES)[number];

let opening: Promise<IDBDatabase> | null = null;

function database(): Promise<IDBDatabase> {
  if (!opening) {
    opening = new Promise((resolve, reject) => {
      const q = indexedDB.open(NAME, 1);
      q.onupgradeneeded = () => {
        for (const s of STORES) q.result.createObjectStore(s);
      };
      q.onsuccess = () => {
        // A phone may drop the connection while the app sleeps: open it anew next time.
        q.result.onclose = () => (opening = null);
        q.result.onversionchange = () => {
          q.result.close();
          opening = null;
        };
        resolve(q.result);
      };
      q.onerror = () => reject(q.error);
    });
    opening.catch(() => (opening = null));
  }
  return opening;
}

/** Run one transaction, once more on a new connection if the old one was lost. */
async function run<T>(stores: Store[], mode: IDBTransactionMode, work: (s: (name: Store) => IDBObjectStore) => IDBRequest<T> | void, again = true): Promise<T | undefined> {
  try {
    const db = await database();
    return await new Promise<T | undefined>((resolve, reject) => {
      const t = db.transaction(stores, mode);
      const q = work((name) => t.objectStore(name));
      t.oncomplete = () => resolve(q ? q.result : undefined);
      t.onabort = () => reject(t.error ?? q?.error);
      t.onerror = () => {};
    });
  } catch (e) {
    const name = (e as DOMException)?.name;
    if (again && (name === 'InvalidStateError' || name === 'UnknownError')) {
      opening = null;
      return run(stores, mode, work, false);
    }
    if (name === 'QuotaExceededError') throw new OwnAudioError('This device has no more room for audio here. What was added before that is kept.');
    throw e;
  }
}

/** Everything kept on this device, by keyOf(book, chapter). */
export async function kept(): Promise<Map<string, Kept>> {
  const all = (await run<Kept[]>(['list'], 'readonly', (s) => s('list').getAll())) ?? [];
  all.sort((x, y) => x.book - y.book || x.chapter - y.chapter);
  return new Map(all.map((k) => [keyOf(k.book, k.chapter), k]));
}

/** A file as it is kept: its bytes. Not the file itself, which an iPhone keeps
 *  only by name, and can no longer read once the browser has been closed. */
interface Bytes {
  bytes: ArrayBuffer;
  type: string;
}
const packed = async (b: Blob): Promise<Bytes> => ({ bytes: await b.arrayBuffer(), type: b.type });
const file = (b: Bytes | undefined) => b && new Blob([b.bytes], { type: b.type });

export const audioOf = (key: string) => run<Bytes>(['audio'], 'readonly', (s) => s('audio').get(key)).then(file);
export const wordsOf = (key: string) => run<Line[] | undefined>(['words'], 'readonly', (s) => s('words').get(key));
export const coverOf = (book: number) => run<Bytes>(['covers'], 'readonly', (s) => s('covers').get(book)).then(file);

/** Take one book off this device, or everything. */
export async function forget(book: number | null, chapters: Iterable<Kept>): Promise<void> {
  if (book === null) {
    await run([...STORES], 'readwrite', (s) => {
      for (const name of STORES) s(name).clear();
    });
    return;
  }
  const keys = [...chapters].filter((k) => k.book === book).map((k) => keyOf(k.book, k.chapter));
  await run([...STORES], 'readwrite', (s) => {
    for (const key of keys) for (const name of ['audio', 'words', 'list'] as const) s(name).delete(key);
    s('covers').delete(book);
  });
}

/** A picture no larger than a phone shows, so a cover never costs megabytes. */
async function smaller(picture: Blob): Promise<Blob> {
  const MOST = 900;
  try {
    const image = await createImageBitmap(picture);
    const k = Math.min(1, MOST / Math.max(image.width, image.height));
    if (k === 1 && picture.size < 400_000) return picture;
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(image.width * k);
    canvas.height = Math.round(image.height * k);
    canvas.getContext('2d')!.drawImage(image, 0, 0, canvas.width, canvas.height);
    image.close();
    return (await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', 0.86))) ?? picture;
  } catch {
    return picture;
  }
}

/** Add the files a reader picked. Each chapter is kept as soon as it is read,
 *  so stopping halfway keeps what was done. */
export async function add(a: Atlas, files: File[], progress: (done: number, total: number) => void): Promise<Added> {
  const place = placer(a);
  const out: Added = { chapters: 0, words: 0, covers: 0, skipped: [] };
  const items: Item[] = [];
  for (const f of files) {
    if (extension(f.name) === 'zip') {
      try {
        items.push(...(await unzip(f)));
      } catch (e) {
        // One bad zip never stops the good ones beside it.
        if (files.length === 1) throw e instanceof OwnAudioError ? e : new OwnAudioError(`${f.name} could not be read.`);
        out.skipped.push(f.name);
      }
    } else items.push({ path: f.webkitRelativePath || f.name, zip: '', size: f.size, open: async (type) => (f.type === type ? f : f.slice(0, f.size, type)) });
  }
  const real = items.filter((it) => !it.path.startsWith('__MACOSX/') && !base(it.path).startsWith('.'));
  const probe = document.createElement('audio');
  const sounds: (Item & { type: string; book: number; chapter: number })[] = [];
  const texts: (Item & { book: number; chapter: number })[] = [];
  const pictures: Item[] = [];
  for (const it of real) {
    const x = extension(it.path);
    if (PICTURE[x]) pictures.push(it);
    if (!AUDIO[x] && !WORDS.has(x)) continue;
    const at = place(it.path, it.zip);
    if (!at || (AUDIO[x] && !probe.canPlayType(AUDIO[x]))) out.skipped.push(base(it.path));
    else if (AUDIO[x]) sounds.push({ ...it, ...at, type: AUDIO[x] });
    else texts.push({ ...it, ...at });
  }

  // Say so before starting when it plainly will not fit.
  const need = sounds.reduce((n, it) => n + it.size, 0);
  const room = await navigator.storage?.estimate?.().catch(() => null);
  if (room?.quota && room.usage !== undefined && need > room.quota - room.usage) {
    const gb = (n: number) => `${(n / 1e9).toFixed(1)} GB`;
    throw new OwnAudioError(`These files need ${gb(need)}, and this device has ${gb(Math.max(0, room.quota - room.usage))} of room here. Add fewer books at a time.`);
  }

  const total = sounds.length + texts.length;
  let done = 0;
  const have = await kept();
  progress(0, total);
  for (const it of sounds) {
    const key = keyOf(it.book, it.chapter);
    const sound = await packed(await it.open(it.type));
    const row: Kept = { book: it.book, chapter: it.chapter, bytes: sound.bytes.byteLength, words: have.get(key)?.words ?? false };
    await run(['audio', 'list'], 'readwrite', (s) => {
      s('audio').put(sound, key);
      s('list').put(row, key);
    });
    have.set(key, row);
    out.chapters++;
    progress(++done, total);
  }
  for (const it of texts) {
    const key = keyOf(it.book, it.chapter);
    const lines = captions(await (await it.open('text/plain')).text());
    const row = have.get(key);
    if (!lines.length || !row) out.skipped.push(base(it.path));
    else {
      row.words = true;
      await run(['words', 'list'], 'readwrite', (s) => {
        s('words').put(lines, key);
        s('list').put(row, key);
      });
      out.words++;
    }
    progress(++done, total);
  }
  for (const it of pictures) {
    const which = pictureOf(a, it.path);
    if (which === null) continue;
    // "cover.jpg" is for the books it came with: those in its zip, or in its folder.
    const folder = it.path.slice(0, it.path.lastIndexOf('/') + 1);
    const books = which === 'all' ? new Set(sounds.filter((s) => s.zip === it.zip && s.path.startsWith(folder)).map((s) => s.book)) : new Set([which]);
    if (!books.size) continue;
    const picture = await packed(await smaller(await it.open(PICTURE[extension(it.path)])));
    await run(['covers'], 'readwrite', (s) => {
      for (const b of books) s('covers').put(picture, b);
    });
    out.covers += books.size;
  }
  return out;
}
