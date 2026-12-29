// Insights on the page: its button among the settings, the notice that says
// what is counted, and the window itself (View.tsx), fetched when it opens.

import './insights.css';
import { useEffect, useState } from 'preact/hooks';
import type { Atlas } from '../../data/atlas';
import { touring } from '../../data/tours';
import { noticeDue, noticeShown, setSharing, used } from '../../data/insights';
import * as S from '../../state';
import { insightsOpen } from './state';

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

export function InsightsHost({ a }: { a: Atlas }) {
  const [impl, setImpl] = useState<View | null>(view);
  const open = insightsOpen.value !== null && !S.guideOpen.value;
  useEffect(() => {
    if (!open || impl) return;
    let live = true;
    load().then(
      (m) => live && setImpl(m),
      () => (insightsOpen.value = null),
    );
    return () => {
      live = false;
    };
  }, [open, impl]);
  return open && impl ? <impl.Insights a={a} /> : null;
}

const BARS = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M2 14h12M4 11.5V8M8 11.5V3M12 11.5V6" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
  </svg>
);

/** In the header, or the "..." menu on a phone, with the other settings. */
export function InsightsButton() {
  return (
    <button
      class="iconbtn themebtn in-open"
      onClick={() => {
        S.viewMenu.value = false;
        used('insights');
        insightsOpen.value = 'yours';
      }}
      title="Your time here, what you open most, and what everyone does"
      aria-label="Insights"
    >
      {BARS}
      <span class="optlabel">Insights</span>
    </button>
  );
}

/** Held at the top of the text until it is answered: what is counted, before anything is. */
export function CountNotice() {
  // A guided tour has a bar of its own in the same place.
  const due = noticeDue.value && touring.value === null;
  // On the screen: not behind the tour, and not under another screen of the phone's.
  const seen = due && !S.guideOpen.value && (!S.phone.value || S.mobilePane.value === 'read');
  useEffect(() => {
    if (seen) noticeShown();
  }, [seen]);
  if (!due) return null;
  return (
    <div class="in-note" role="region" aria-label="What is counted">
      <p>
        Bible Atlas counts the time spent here and which verses and buttons get used, and shows everyone the totals. No names, and never what you type.{' '}
        <button type="button" class="mine-link" onClick={() => (insightsOpen.value = 'everyone')}>
          See the totals
        </button>
      </p>
      <div>
        <button type="button" class="btn" onClick={() => setSharing(true)}>
          OK
        </button>
        <button type="button" class="btn" onClick={() => setSharing(false)}>
          Don’t count me
        </button>
      </div>
    </div>
  );
}
