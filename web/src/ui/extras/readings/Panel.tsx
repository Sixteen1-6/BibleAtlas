// The panel behind "Some copies add …": the verse in this Bible on one side,
// what the other texts have on the other, with a letter tying each to its place.

import '../readings.css';
import type { ComponentChildren } from 'preact';
import type { Atlas } from '../../../data/atlas';
import { retryFailed, useJson } from '../data';
import { Lead, Passage, SideBySide, SourceNote, refName, usePassage } from '../kit';
import { NotLoaded } from '../lazy';
import { levelAtLeast } from '../level';
import type { PanelProps, VerseRef } from '../types';
import { ADDS, type Data, LACKS, type Note, type NotesFile, type Other } from './model';

const letter = (i: number) => String.fromCharCode(97 + i);

/** "the Dead Sea Scrolls, the old Greek translation and the old Latin translation" */
function list(names: readonly string[]): string {
  return names.length < 2 ? (names[0] ?? '') : `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`;
}

/** The verse's words with each footnote's letter where it stands, and words
 * that other texts leave out marked. */
function Marked({ text, notes }: { text: string; notes: readonly Note[] }) {
  const cuts = new Set([0, text.length]);
  const spans = notes.flatMap((n) => n.others.flatMap((o) => (o.m ? [o.m] : [])));
  for (const [x, z] of spans) cuts.add(x).add(z);
  for (const n of notes) if (n.at !== null) cuts.add(n.at);
  const at = [...cuts].filter((c) => c <= text.length).sort((x, y) => x - y);
  const out: ComponentChildren[] = [];
  at.forEach((from, i) => {
    notes.forEach((n, k) => {
      if (n.at === from) out.push(<sup key={`s${k}`} class="x-readings-mark">{letter(k)}</sup>);
    });
    const to = at[i + 1];
    if (to === undefined) return;
    const part = text.slice(from, to);
    out.push(spans.some(([x, z]) => x <= from && to <= z) ? <mark key={from} class="x-readings-some">{part}</mark> : part);
  });
  return <>{out}</>;
}

function heading(a: Atlas, o: Other): string {
  if (o.p) return `Leave out ${refName(a, o.p[0], o.p[1])}`;
  if (o.k === LACKS) return o.q.length ? 'Leave out these words' : 'Leave out this verse';
  if (o.k === ADDS) return o.n !== null ? `Add verse ${o.n}` : 'Add these words';
  return 'Read';
}

function OtherText({ a, o }: { a: Atlas; o: Other }) {
  const who = list(o.who);
  return (
    <div class="x-readings-other">
      <h4>{heading(a, o)}</h4>
      {o.q.map((q, i) => (
        <p key={q} class="x-readings-words">
          {i > 0 && <span class="x-readings-or">or </span>}“{q.replace(/“/g, '‘').replace(/”/g, '’')}”
        </p>
      ))}
      <p class="x-readings-who">
        In {who}.
      </p>
    </div>
  );
}

/** A footnote that is not split into who reads what, given whole. */
function Printed({ n }: { n: Note }) {
  return (
    <div class="x-readings-other">
      <h4>The footnote says</h4>
      <p class="x-readings-words">{n.foot}</p>
      {!!n.names?.length && <p class="x-readings-who">{n.names.map(([short, says]) => `${short}: ${says}`).join(' · ')}</p>}
    </div>
  );
}

function One({ a, on, notes, navigate }: { a: Atlas; on: VerseRef; notes: readonly Note[]; navigate: (v: VerseRef) => void }) {
  const rows = usePassage(a, on);
  const text = rows?.[0]?.[0];
  const name = refName(a, on);
  return (
    <SideBySide>
      <section class="xt-passage" aria-label={`${name} in this Bible`}>
        <h3 class="x-readings-side">In this Bible</h3>
        <button type="button" class="xt-pref" data-lv={on} onClick={() => navigate(on)} title={`Read ${name} in its chapter`}>
          {name} <span aria-hidden="true">›</span>
        </button>
        <p class="xt-ptext">{text === undefined ? '…' : <Marked text={text} notes={notes} />}</p>
        {notes.map((n, i) =>
          n.likely || n.follows.length ? (
            <p key={i} class="x-readings-who">
              {notes.length > 1 && <sup class="x-readings-mark">{letter(i)}</sup>}
              {n.likely ? 'The translators call this the probable wording.' : `${n.near ? 'Close to' : 'As in'} ${list(n.follows)}.`}
            </p>
          ) : null,
        )}
      </section>
      <section class="xt-passage" aria-label="In other texts">
        <h3 class="x-readings-side">In other texts</h3>
        {notes.map((n, i) => (
          <div key={i} class="x-readings-note">
            {n.at !== null && <sup class="x-readings-mark">{letter(i)}</sup>}
            <div>
              {n.others.length === 0 && <Printed n={n} />}
              {n.others.map((o, k) => (
                <OtherText key={k} a={a} o={o} />
              ))}
            </div>
          </div>
        ))}
      </section>
    </SideBySide>
  );
}

export function Panel({ a, verse, navigate }: PanelProps<Data>) {
  const file = useJson<NotesFile>(a, 'extras/readings/notes.json');
  if (file === null) return <NotLoaded again={retryFailed} />;
  const notes = file?.notes[verse];
  if (!notes) return <p class="xt-wait">…</p>;
  // A verse left to a footnote (Matthew 17:21) is told from the verse the footnote is on.
  const by = new Map<VerseRef, Note[]>();
  for (const n of notes) by.set(n.on, [...(by.get(n.on) ?? []), n]);
  const parted = notes.filter((n) => n.others.length > 0);
  const passage = notes[0].others.find((o) => o.p);
  return (
    <>
      <Lead>
        {passage
          ? 'Some old copies of the Bible do not have this passage.'
          : notes.some((n) => n.on !== verse && !n.others.length)
            ? 'The old copies of the Bible differ on this passage.'
            : `The old copies and translations of this verse differ in ${notes.length === 1 ? 'one place' : `${notes.length} places`}.`}
      </Lead>
      {[...by].map(([on, ns]) => (
        <One key={on} a={a} on={on} notes={ns} navigate={navigate} />
      ))}
      {levelAtLeast('deep') && (
        <>
          {/* One given whole above is not given twice. */}
          {parted.length > 0 && <h3>{parted.length === 1 ? 'The footnote as printed' : 'The footnotes as printed'}</h3>}
          {parted.map((n, i) => (
            <p key={i} class="x-readings-foot">
              {refName(a, n.on)}: {n.foot}
            </p>
          ))}
          <h3>The original words</h3>
          <Passage a={a} from={notes[0].on} navigate={navigate} />
        </>
      )}
      <SourceNote>From the Berean Standard Bible’s own footnotes, public domain.</SourceNote>
    </>
  );
}
