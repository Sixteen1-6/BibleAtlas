// The only files of the build the server can read, on this computer (files.ts)
// or hosted (hosted-files.ts): the open texts, links, words, themes, people,
// places and passages told or quoted twice. Everything else in the build
// (commentary, study notes, dictionaries, Ask the Bible's answers) is refused,
// and so is any address outside the data folder. The ESV and the NET are not in
// the build at all.

const OPEN = [
  /^(meta|lemmas|words|themes|shelf|tours)\.json$/,
  /^(atlas|start|roots|english)\.bin$/,
  /^bsb\.txt$/,
  /^search\/(kjv|asv)\.txt$/,
  /^text\/[1-3]?[A-Za-z]+\/\d+\.json$/,
  /^(naves|extras\/parallels|extras\/peshitta)\/[1-3]?[A-Za-z]+\.json$/,
  // Nave's index of subjects, which the site's build keeps beside Ask's files.
  /^ask\/(index|topics\/\d+)\.json$/,
  /^(lex|forms)\/\d+\.json$/,
  /^extras\/(people|journeys|parallels|quotes|readings|prophecies|real-map|peshitta)\.json$/,
  /^extras\/(quotes|readings|prophecies)\/notes\.json$/,
  /^extras\/real-map\/(places|people|events)\.json$/,
];

export function isOpen(name: string): boolean {
  return OPEN.some((r) => r.test(name));
}

/** "/data/<name>?..." -> its name, if the server may read it. */
export function openName(url: string): string {
  const name = url.replace(/^\/data\//, '').replace(/\?.*$/, '');
  if (!isOpen(name)) throw new Error(`${name} is not one of the open files this server reads`);
  return name;
}
