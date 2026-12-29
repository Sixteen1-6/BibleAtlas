// The Insights window: the reader's own time and most-opened verses, from this
// browser alone, and everyone's, from the counts server (server/counts). Both
// sides are the same few pieces: figures, one chart of days, and lists.

import type { ComponentChildren } from 'preact';
import { useEffect, useMemo, useState } from 'preact/hooks';
import { type Atlas, chapterName, label } from '../../data/atlas';
import features from '../../data/features.json';
import buttons from './buttons.json';
import { COUNTS, type Own, dayOf, forgetOwn, keeping, own, setKeeping, setSharing, sharing, upToDate } from '../../data/insights';
import { lightTheme } from '../ThemeThread';
import * as S from '../../state';
import { fromOsis } from '../../url';
import { Window } from '../Window';
import { insightsOpen } from './state';

const close = () => (insightsOpen.value = null);

/** The counts server's sums (server/counts/worker.mjs, addUp). */
interface Sums {
  n: Record<string, number>;
  top: Partial<Record<Kind, [name: string, n: number][]>>;
  /** How many different ones, and how many times in all. */
  sum: Partial<Record<Kind, [kinds: number, total: number]>>;
}
interface Totals {
  at: string;
  since: string | null;
  today: string;
  days: [day: string, visits: number, devices: number, secs: number][];
  all: Sums;
  month: Sums;
}
/** Verses, chapters, seconds in chapters, themes and words: the long lists. */
type Kind = 'v' | 'c' | 't' | 'h' | 'w';

// ------------------------------------------------------------ words for numbers

const num = (n: number) => n.toLocaleString();
const many = (n: number, one: string, more = `${one}s`) => `${num(n)} ${n === 1 ? one : more}`;

function time(secs: number): string {
  if (secs < 60) return many(secs, 'second');
  const min = Math.round(secs / 60);
  if (min < 60) return many(min, 'minute');
  const h = Math.floor(min / 60);
  return min % 60 && h < 100 ? `${many(h, 'hour')} ${min % 60} min` : many(h, 'hour');
}

/** "2026-12-29" as "December 29", with its year when that is not this one. */
function dayName(day: string, short = false): string {
  const [y, m, d] = day.split('-').map(Number);
  return new Date(y, m - 1, d).toLocaleDateString('en-US', { month: short ? 'short' : 'long', day: 'numeric', year: y === new Date().getFullYear() ? undefined : 'numeric' });
}

function dayBefore(day: string, n: number): string {
  const [y, m, d] = day.split('-').map(Number);
  return dayOf(new Date(y, m - 1, d - n, 12).getTime());
}

/** "2.4 a visit", or "once in 25 visits" for what is seldom used. */
function perVisit(n: number, visits: number): string {
  const each = n / visits;
  return each >= 0.1 ? `${average(n, visits)} a visit` : `once in ${num(Math.round(1 / each))} visits`;
}
const average = (n: number, visits: number) => (n / visits < 10 ? String(Number((n / visits).toFixed(1))) : num(Math.round(n / visits)));

const LEVEL: Record<string, string> = { simple: 'Simple', study: 'Study', deep: 'Deep' };
const VERSION: Record<string, string> = { BSB: 'Berean Standard Bible', NET: 'NET Bible', ESV: 'English Standard Version' };
const DEVICE: Record<string, string> = { phone: 'Phone', tablet: 'Tablet', computer: 'Computer' };
const BROWSER: Record<string, string> = { chrome: 'Chrome', safari: 'Safari', firefox: 'Firefox', edge: 'Edge', samsung: 'Samsung Internet', other: 'Another browser' };
const LOOK: Record<string, string> = { light: 'Light', dark: 'Dark' };
const FROM: Record<string, string> = {
  none: 'Opened it directly', other: 'Another site', google: 'Google', bing: 'Bing', duckduckgo: 'DuckDuckGo', yahoo: 'Yahoo', facebook: 'Facebook', instagram: 'Instagram', x: 'X',
  reddit: 'Reddit', youtube: 'YouTube', whatsapp: 'WhatsApp', github: 'GitHub',
};
const OPENED: Record<string, string> = { ok: 'Opened well', slow: 'Took over 10 seconds', error: 'Something went wrong' };
let regions: Intl.DisplayNames | null = null;
function country(code: string): string {
  try {
    return (regions ??= new Intl.DisplayNames('en', { type: 'region' })).of(code) ?? code;
  } catch {
    return code;
  }
}
function hour(h: string): string {
  const at = (n: number) => `${n % 12 || 12} ${n % 24 < 12 ? 'AM' : 'PM'}`;
  return `${at(Number(h))} to ${at(Number(h) + 1)}`;
}

// ------------------------------------------------------------ the pieces

interface Row {
  key: string;
  name: string;
  /** Beside the name, quieter. */
  about?: string;
  n: number;
  go?: () => void;
}

const SHORT = 5;

/** A list with the largest first: a name, a thin bar, and the number. */
function List({ title, rows, say = num, bars = true, short = SHORT, most = false }: { title: string; rows: Row[]; say?: (n: number) => string; bars?: boolean; short?: number; most?: boolean }) {
  const [all, setAll] = useState(false);
  if (!rows.length) return null;
  const top = Math.max(...rows.map((r) => r.n), 1);
  // One more is not worth a button.
  const shown = all || rows.length <= short + 1 ? rows : rows.slice(0, short);
  return (
    <section class="in-list">
      <h3>{title}</h3>
      <ol>
        {shown.map((r) => {
          const words = (
            <>
              <span class="in-name">
                {r.name}
                {r.about && <i>{r.about}</i>}
              </span>
              <span class="in-n">{say(r.n)}</span>
              {bars && r.n > 0 && <span class="in-bar" style={{ width: `${Math.max(1, (100 * r.n) / top)}%` }} aria-hidden="true" />}
            </>
          );
          return (
            <li key={r.key}>
              {r.go ? (
                <button type="button" class="in-row" onClick={r.go}>
                  {words}
                </button>
              ) : (
                <div class="in-row">{words}</div>
              )}
            </li>
          );
        })}
      </ol>
      {shown.length < rows.length && (
        <button type="button" class="mine-link" onClick={() => setAll(true)}>
          Show {most && rows.length >= 100 ? 'the first' : 'all'} {rows.length}
        </button>
      )}
    </section>
  );
}

function Figures({ of }: { of: [value: string, name: string][] }) {
  return (
    <dl class="in-figs">
      {of.map(([value, name]) => (
        <div key={name}>
          <dt>{name}</dt>
          <dd>{value}</dd>
        </div>
      ))}
    </dl>
  );
}

const DAYS = 30;

/** The last 30 days, one column each. The line over them reads the day pointed at. */
function Days({ title, today, of, say }: { title: string; today: string; of: Map<string, number>; say: (day: string, n: number) => string }) {
  const days = useMemo(() => Array.from({ length: DAYS }, (_, i) => dayBefore(today, DAYS - 1 - i)), [today]);
  const [on, setOn] = useState<string | null>(null);
  const top = Math.max(...days.map((d) => of.get(d) ?? 0), 1);
  const best = days.reduce((x, d) => ((of.get(d) ?? 0) > (of.get(x) ?? 0) ? d : x), days[DAYS - 1]);
  const read = on ?? best;
  return (
    <section class="in-days">
      <h3>{title}</h3>
      <p aria-live="polite">
        <b>{dayName(read)}</b> {say(read, of.get(read) ?? 0)}
        {on === null && <span class="muted"> · the busiest day</span>}
      </p>
      <div class="in-cols" role="group" aria-label={title} onPointerLeave={() => setOn(null)}>
        {days.map((d) => (
          <button key={d} type="button" data-on={d === read} tabIndex={d === read ? 0 : -1} aria-label={`${dayName(d)}: ${say(d, of.get(d) ?? 0)}`} onPointerEnter={() => setOn(d)} onFocus={() => setOn(d)} onClick={() => setOn(d)}
            onKeyDown={(e) => {
              const to = e.key === 'ArrowLeft' ? (e.currentTarget.previousElementSibling as HTMLElement | null) : e.key === 'ArrowRight' ? (e.currentTarget.nextElementSibling as HTMLElement | null) : null;
              if (to) (e.preventDefault(), to.focus());
            }}
          >
            <span style={{ height: of.get(d) ? `max(3px, ${(100 * of.get(d)!) / top}%)` : 0 }} />
          </button>
        ))}
      </div>
      <div class="in-axis" aria-hidden="true">
        <span>{dayName(days[0], true)}</span>
        <span>Today</span>
      </div>
    </section>
  );
}

function Switch({ on, set, children }: { on: boolean; set: (on: boolean) => void; children: ComponentChildren }) {
  return (
    <label class="in-switch">
      <input type="checkbox" role="switch" checked={on} onChange={(e) => set(e.currentTarget.checked)} />
      <span>{children}</span>
    </label>
  );
}

// ------------------------------------------------------------ names that lead somewhere

/** Turns counted names into rows a reader understands and can follow. */
function useRows(a: Atlas) {
  return useMemo(() => {
    const books = new Map(a.books.map((b, i) => [b.osis, i]));
    const verse = ([id, n]: [string, number]): Row | null => {
      const v = fromOsis(a, id);
      return v === null
        ? null
        : { key: id, name: label(a, v), n, go: () => (close(), S.selectVerse(v, { openTab: true }), (S.mobilePane.value = 'read')) };
    };
    const chapter = ([id, n]: [string, number]): Row | null => {
      const [osis, c] = id.split('.');
      const book = books.get(osis);
      if (book === undefined) return null;
      const go = () => {
        close();
        S.selectVerse(null);
        S.reading.value = { book, chapter: Number(c) };
        S.mobilePane.value = 'read';
        document.querySelector('.reader')?.scrollTo({ top: 0 });
      };
      return { key: id, name: `${chapterName(a.books[book])} ${c}`, n, go };
    };
    const theme = ([id, n]: [string, number]): Row | null => {
      const t = a.themes.find((x) => x.id === id);
      return t ? { key: id, name: t.name, n, go: () => (close(), (S.tab.value = 'themes'), (S.mobilePane.value = 'study'), void lightTheme(a, id)) } : null;
    };
    const L = a.lemmas;
    const word = ([id, n]: [string, number]): Row | null => {
      const r = L.key.indexOf(id);
      return r < 0 ? null : { key: id, name: L.translit[r], about: L.gloss[r], n, go: () => (close(), S.openRoot(r)) };
    };
    const real = (r: Row | null): r is Row => r !== null;
    const make: Record<Kind, (x: [string, number]) => Row | null> = { v: verse, c: chapter, t: chapter, h: theme, w: word };
    return (kind: Kind, list: [string, number][] = []) => list.map(make[kind]).filter(real);
  }, [a]);
}

/** The counts of one kind, "f." say, largest first, under plain names. */
function named(n: Record<string, number>, kind: string, name: (id: string) => string | undefined): Row[] {
  return Object.entries(n)
    .filter(([k]) => k.startsWith(`${kind}.`))
    .map(([k, x]) => ({ key: k, name: name(k.slice(2)) ?? '', n: x }))
    .filter((r) => r.name)
    .sort((x, y) => y.n - x.n);
}
const FEATURES = Object.entries(features as Record<string, string>);
const BUTTONS = (buttons as string[][]).map(([id, label]): [string, string] => [id, label]);
/** Every feature or button there is, the most used first and then those not used yet. */
function every(n: Record<string, number>, kind: 'f' | 'k'): Row[] {
  const all = (kind === 'f' ? FEATURES : BUTTONS).map(([id, name]) => ({ key: `${kind}.${id}`, name, n: n[`${kind}.${id}`] ?? 0 }));
  return all.sort((x, y) => y.n - x.n);
}
const pressed = (n: Record<string, number>) => BUTTONS.reduce((sum, [id]) => sum + (n[`k.${id}`] ?? 0), 0);

// ------------------------------------------------------------ yours

function longest(o: Own, kind: Kind): [string, number][] {
  return Object.entries(o.n)
    .filter(([k]) => k.startsWith(`${kind}.`))
    .map(([k, n]): [string, number] => [k.slice(2), n])
    .sort((x, y) => y[1] - x[1]);
}

function when(ms: number): string {
  const day = dayOf(ms);
  const today = dayOf(Date.now());
  const at = new Date(ms).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
  return `${day === today ? 'today' : day === dayBefore(today, 1) ? 'yesterday' : dayName(day)}, ${at}`;
}

function Yours({ a }: { a: Atlas }) {
  const rows = useRows(a);
  const [asking, setAsking] = useState(false);
  useEffect(() => {
    upToDate();
    const t = setInterval(upToDate, 15_000);
    return () => clearInterval(t);
  }, []);
  const o = own.value;
  const secs = o?.n['s.secs'] ?? 0;
  const listened = o?.n['s.listen'] ?? 0;
  const days = o ? Object.keys(o.days).length : 0;
  const verses = o ? longest(o, 'v') : [];
  const chapters = o ? longest(o, 'c') : [];
  const recent = o ? o.recent.map(([id, at]) => ({ ...rows('v', [[id, at]])[0], about: when(at) })).filter((r) => r.name) : [];
  return (
    <>
      {!keeping.value ? (
        <p class="in-lead">Your own history is off, and nothing is kept.</p>
      ) : !o ? (
        <p class="in-lead">Open a verse or read for a moment, and it shows here.</p>
      ) : (
        <>
          <p class="in-hero">
            <b>{time(secs)}</b>
            <span>
              here since {dayName(o.since)}, on {many(days, 'day')}
              {listened >= 60 && `, and ${time(listened)} of listening`}
            </span>
          </p>
          <Figures
            of={[
              [num(verses.length), verses.length === 1 ? 'verse opened' : 'verses opened'],
              [num(chapters.length), chapters.length === 1 ? 'chapter opened' : 'chapters opened'],
              [num(Math.max(1, o.n['s.visits'] ?? 1)), (o.n['s.visits'] ?? 1) <= 1 ? 'visit' : 'visits'],
            ]}
          />
          {days > 1 && <Days title="Your last 30 days" today={dayOf(Date.now())} of={new Map(Object.entries(o.days).map(([d, [s]]) => [d, s]))} say={(_, s) => (s ? time(s) : 'not here')} />}
          <List title="Where you spend the most time" rows={rows('t', longest(o, 't'))} say={time} />
          <List title="Verses you open most" rows={rows('v', verses)} say={(n) => many(n, 'time')} />
          <List title="Opened last" rows={recent} say={() => ''} bars={false} />
          <List title="What you use most" rows={every(o.n, 'f').filter((r) => r.n)} say={(n) => many(n, 'time')} />
          <List title="Buttons you press most" rows={every(o.n, 'k').filter((r) => r.n)} say={(n) => many(n, 'time')} />
          <List title="Themes you open" rows={rows('h', longest(o, 'h'))} say={(n) => many(n, 'time')} />
          <List title="Words you study" rows={rows('w', longest(o, 'w'))} say={(n) => many(n, 'time')} />
        </>
      )}
      <div class="in-foot">
        <p>Your history is kept only in this browser, on this device. It is never sent, and no one else can see it. Another device or browser keeps its own.</p>
        <Switch on={keeping.value} set={(on) => (setAsking(false), on ? setKeeping(true) : own.peek() ? setAsking(true) : setKeeping(false))}>
          Keep my history here
        </Switch>
        {asking ? (
          <p class="in-ask" role="alert">
            This erases the history kept here.{' '}
            <button type="button" class="btn" onClick={() => (setAsking(false), setKeeping(false))}>
              Turn off and erase
            </button>{' '}
            <button type="button" class="btn" onClick={() => setAsking(false)}>
              Keep it
            </button>
          </p>
        ) : (
          keeping.value && o && <Erase />
        )}
      </div>
    </>
  );
}

function Erase() {
  const [sure, setSure] = useState(false);
  return sure ? (
    <p class="in-ask" role="alert">
      Erase all of it? This cannot be undone.{' '}
      <button type="button" class="btn" onClick={() => (setSure(false), forgetOwn())}>
        Erase
      </button>{' '}
      <button type="button" class="btn" onClick={() => setSure(false)}>
        Keep it
      </button>
    </p>
  ) : (
    <button type="button" class="mine-link" onClick={() => setSure(true)}>
      Erase my history
    </button>
  );
}

// ------------------------------------------------------------ everyone

function Everyone({ a }: { a: Atlas }) {
  const rows = useRows(a);
  const [t, setT] = useState<Totals | 'failed' | null>(null);
  const [span, setSpan] = useState<'all' | 'month'>('all');
  const [tries, setTries] = useState(0);
  useEffect(() => {
    let live = true;
    setT(null);
    fetch(`${COUNTS}/`, { credentials: 'omit', signal: AbortSignal.timeout(20_000) })
      .then((r) => (r.ok ? (r.json() as Promise<Totals>) : Promise.reject(new Error(String(r.status)))))
      .then(
        (x) => live && setT(x),
        () => live && setT('failed'),
      );
    return () => {
      live = false;
    };
  }, [tries]);

  const foot = (
    <div class="in-foot">
      <Switch on={sharing.value !== 'off'} set={setSharing}>
        Count my visits too
      </Switch>
      <details>
        <summary>How this is counted</summary>
        <p>When you leave the page, it sends how many times each verse, chapter and button was opened and how long the page was in use. A new visit also adds one to its country, its kind of device and browser, light or dark, its level and translation, its hour of the day, and the search engine or well-known site it came from. The server adds those numbers to the totals and keeps nothing else.</p>
        <p>There is no account, name, address or number for you or your device, and no list of who opened what. What you type in search, questions and notes is never sent; only that search or notes were used. Each count stands by itself, so no one can tell which country opened which verse.</p>
        <p>“Devices” counts browsers, so one person with a phone and a computer counts as two. The clock stops when the page is hidden or nothing has been touched for two minutes. The totals are added up about every ten minutes.</p>
      </details>
      {t && t !== 'failed' && (
        <p>
          <a href={`${COUNTS}/all.csv`}>Download every count</a> as a spreadsheet file.
        </p>
      )}
    </div>
  );
  if (t === null) return <p class="in-lead muted">Adding it up…</p>;
  if (t === 'failed')
    return (
      <>
        <p class="in-lead">
          The totals could not be loaded just now.{' '}
          <button type="button" class="mine-link" onClick={() => setTries(tries + 1)}>
            Try again
          </button>
        </p>
        {foot}
      </>
    );
  const months = t.since !== null && t.since.slice(0, 7) !== t.today.slice(0, 7);
  const k = months && span === 'month' ? t.month : t.all;
  const visits = k.n['s.visits'] ?? 0;
  if (!t.since || !visits)
    return (
      <>
        <p class="in-lead">Counting has just begun. The first totals show within about ten minutes of a visit.</p>
        {foot}
      </>
    );
  const day = new Map(t.days.map((d) => [d[0], d]));
  const times = (n: number) => many(n, 'time');
  const inVisits = (n: number) => many(n, 'visit');
  const each = (n: number) => (n ? `${times(n)}, ${perVisit(n, visits)}` : 'not yet');
  return (
    <>
      {months && (
        <div class="seg in-span" role="group" aria-label="How far back">
          <button type="button" aria-pressed={span === 'all'} onClick={() => setSpan('all')}>
            All time
          </button>
          <button type="button" aria-pressed={span === 'month'} onClick={() => setSpan('month')}>
            This month
          </button>
        </div>
      )}
      <p class="in-hero">
        <b>{time(k.n['s.secs'] ?? 0)}</b>
        <span>spent here by everyone {k === t.month ? 'this month' : `since ${dayName(t.since)}`}</span>
      </p>
      <Figures
        of={[
          [num(visits), visits === 1 ? 'visit' : 'visits'],
          [num(k.n['s.new'] ?? 0), k === t.month ? 'new devices' : k.n['s.new'] === 1 ? 'device' : 'devices'],
          [num(k.sum.v?.[1] ?? 0), 'times a verse was opened'],
        ]}
      />
      <h3>On average, a visit</h3>
      <Figures
        of={[
          [time(Math.round((k.n['s.secs'] ?? 0) / visits)).replace(/ minutes?$/, ' min'), 'long'],
          [average(k.sum.v?.[1] ?? 0, visits), 'verses opened'],
          [average(pressed(k.n), visits), 'buttons pressed'],
        ]}
      />
      <List title="Features people use" rows={every(k.n, 'f')} say={each} short={8} />
      <List title="Every button" rows={every(k.n, 'k')} say={each} short={8} />
      {t.days.length > 1 && (
        <Days
          title="Visits in the last 30 days"
          today={t.today}
          of={new Map(t.days.map((d) => [d[0], d[1]]))}
          say={(d, n) => (n ? `${many(n, 'visit')}, ${time(day.get(d)?.[3] ?? 0)}` : 'no visits')}
        />
      )}
      <List title="Verses opened most" rows={rows('v', k.top.v)} say={times} most />
      <List title="Chapters people spend the most time in" rows={rows('t', k.top.t)} say={time} most />
      <List title="Themes opened most" rows={rows('h', k.top.h)} say={times} />
      <List title="Hebrew and Greek words studied most" rows={rows('w', k.top.w)} say={times} most />
      <details class="in-more">
        <summary>About the visits</summary>
        <List title="Countries" rows={named(k.n, 'g', country)} say={inVisits} />
        <List title="Phone or computer" rows={named(k.n, 'd', (id) => DEVICE[id])} say={inVisits} />
        <List title="Browser" rows={named(k.n, 'a', (id) => BROWSER[id])} say={inVisits} />
        <List title="Light or dark" rows={named(k.n, 'n', (id) => LOOK[id])} say={inVisits} />
        <List title="Simple, Study or Deep" rows={named(k.n, 'l', (id) => LEVEL[id])} say={inVisits} />
        <List title="Translation" rows={named(k.n, 'b', (id) => VERSION[id])} say={inVisits} />
        <List title="Where people came from" rows={named(k.n, 'r', (id) => FROM[id])} say={inVisits} />
        <List title="Time of day, by each reader’s own clock" rows={named(k.n, 'o', hour)} say={inVisits} />
        <List title="How the page opened" rows={named(k.n, 'p', (id) => OPENED[id])} say={times} />
      </details>
      {foot}
    </>
  );
}

export function Insights({ a }: { a: Atlas }) {
  const side = insightsOpen.value ?? 'yours';
  return (
    <Window title="Insights" close={close} class="in-win">
      {COUNTS && (
        <div class="in-sides">
          <div class="seg" role="group" aria-label="Whose">
            <button type="button" aria-pressed={side === 'yours'} onClick={() => (insightsOpen.value = 'yours')}>
              Yours
            </button>
            <button type="button" aria-pressed={side === 'everyone'} onClick={() => (insightsOpen.value = 'everyone')}>
              Everyone
            </button>
          </div>
        </div>
      )}
      <div class="mine-body in-body" key={side}>
        {side === 'everyone' ? <Everyone a={a} /> : <Yours a={a} />}
      </div>
    </Window>
  );
}
