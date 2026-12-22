// Two readings: where the old copies and translations of the Bible differ.
//
// The line, at Study and Deep, under a verse it applies to:
//   "Some copies add “without cause”"
//   "The Hebrew text reads “Noph” and 1 more"
//
// The panel: the verse as this Bible has it, with the place marked, beside the
// other wording and the texts that have it; at Deep, the footnote as printed.
// All of it comes from the Berean Standard Bible's own footnotes
// (crates/atlas-cli/src/extra_readings.rs).

import type { ComponentType } from 'preact';
import { Waiting, lazyCode, useCode } from './lazy';
import { type Data, lineOf, load } from './readings/model';
import { type PanelProps, defineExtra } from './types';

const loadPanel = lazyCode((): Promise<ComponentType<PanelProps<Data>>> => import('./readings/Panel').then((m) => m.Panel));

function Panel(props: PanelProps<Data>) {
  const code = useCode(loadPanel);
  const C = code.got;
  return C ? <C {...props} /> : <Waiting code={code} />;
}

export default defineExtra<Data>({
  id: 'readings',
  order: 16,
  title: 'Two readings',
  level: 'study',
  load,
  note(verse, d) {
    const l = d.get(verse);
    return l ? lineOf(l) : null;
  },
  warm: () => [loadPanel, 'extras/readings/notes.json'],
  Panel,
});
