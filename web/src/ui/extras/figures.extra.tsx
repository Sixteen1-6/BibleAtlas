// How it is written: at Deep, where Scripture sets two lines side by side
// (said again, set opposite, built up, mirrored or taking turns), speaks in a
// figure (one thing named for another, God spoken of in human terms), or sets
// two people side by side.
//
// The line, under the verses a note sits under, is the note's own short line:
//   "Two lines, two ways: the righteous and the wicked"     (Psalm 1:6)
//   "A mirror: hearts, ears, eyes, then eyes, ears, hearts"  (Isaiah 6:10)
// The panel shows the BSB words in their lines with the pairs joined by arcs
// on a small night sky, what the form is in its source's own words, and the
// writers who name it, each in his own words.
//
// The notes are drawn from Christian writers, so the panel stays closed until
// the reader finishes the commentary notice (ui/commentary). The data is
// written and checked by crates/atlas-cli/src/extra_figures.rs; a book's notes
// load the first time one of its verses is shown at Deep. The panel's code
// loads the first time a reader opens it.

import './figures.css';
import { readerHere } from './first-move';
import { startMapArcs } from './figures/MapArcs';
import { type Data, SOURCE, lineAt, load, notesAt } from './figures/model';
import { type PanelProps, defineExtra } from './types';
import { Waiting, lazyCode, useCode } from './lazy';

const loadPanel = lazyCode(() => import('./figures/Panel').then((m) => m.Panel));

function Panel(props: PanelProps<Data>) {
  const code = useCode(loadPanel);
  const P = code.got;
  return P ? <P {...props} /> : <Waiting code={code} />;
}

export default defineExtra<Data>({
  id: 'figures',
  order: 13,
  title: 'How it is written',
  level: 'deep',
  async load(a) {
    await readerHere('figures');
    const d = await load(a);
    startMapArcs(a, d);
    return d;
  },
  note(verse, d) {
    return lineAt(d, verse);
  },
  warm: () => [loadPanel],
  Panel,
  commentary: 'verse',
  closed(verse, d) {
    const ns = notesAt(d, verse) ?? [];
    if (!ns.length) return null;
    return { line: 'Christian writers note how this verse is written.', button: ns.length > 1 ? 'Show the notes' : 'Show the note', source: SOURCE };
  },
});
