// "Your own audio": a reader can add recordings of the Bible they already
// have, with their words, and listen to them beside the text. The files stay
// on their device (data/own-audio.ts). This file is what every visit loads:
// the two buttons and a host that fetches the rest only when it is needed.

import { useEffect, useState } from 'preact/hooks';
import type { Atlas } from '../../data/atlas';
import * as S from '../../state';
import { hasOwn, now, own, playing, windowOpen } from './state';

type View = typeof import('./View');
let loading: Promise<View> | null = null;
let view: View | null = null;

function load(): Promise<View> {
  if (!loading) {
    loading = import('./View').then((m) => (view = m));
    loading.catch(() => (loading = null));
  }
  return loading;
}

const WAVES = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M2 9V8a6 6 0 0 1 12 0v1" fill="none" stroke="currentColor" stroke-width="1.5" />
    <rect x="1.5" y="8.5" width="3" height="5" rx="1.2" fill="currentColor" />
    <rect x="11.5" y="8.5" width="3" height="5" rx="1.2" fill="currentColor" />
  </svg>
);

/** In the header, or the "..." menu on a phone. */
export function OwnAudioButton() {
  return (
    <button
      class="iconbtn themebtn oa-open"
      onClick={() => {
        S.viewMenu.value = false;
        windowOpen.value = true;
      }}
      title="Listen to a recording of the Bible you have, kept on this device"
      aria-label="Your own audio"
    >
      {WAVES}
      <span class="optlabel">Your own audio</span>
    </button>
  );
}

/** Beside the chapter's name, only when this device keeps a recording of it. */
export function Listen({ book, chapter }: { book: number; chapter: number }) {
  const has = own.value.has(`${book}.${chapter}`);
  const n = now.value;
  const here = n?.book === book && n.chapter === chapter;
  useEffect(() => {
    if (has) void load().then((m) => m.prepare(book, chapter));
  }, [has, book, chapter]);
  if (!has) return null;
  const on = here && playing.value;
  return (
    <button class="btn oa-listen" aria-pressed={on} onClick={() => view?.listen(book, chapter)}>
      {WAVES} {on ? 'Pause' : 'Listen'}
    </button>
  );
}

/** The player bar, the full player and the window, inside the reading area. */
export function OwnAudioHost({ a }: { a: Atlas }) {
  const [impl, setImpl] = useState<View | null>(view);
  const wanted = hasOwn.value || windowOpen.value;
  useEffect(() => {
    if (!wanted || impl) return;
    let live = true;
    load().then(
      (m) => live && setImpl(m),
      () => (windowOpen.value = false),
    );
    return () => {
      live = false;
    };
  }, [wanted, impl]);
  return impl ? <impl.OwnAudio a={a} /> : null;
}
