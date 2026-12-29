// What build.mjs supplies: the engine (bytes, or a compiled module when
// hosted), the hosted server's own files, Strong's dictionaries, the
// site's reading of the places data, and Vite's base address.
declare module '*.wasm' {
  const engine: Uint8Array<ArrayBuffer> | WebAssembly.Module;
  export default engine;
}

declare module 'atlas:held' {
  /** The data files packed into the hosted server, by name. */
  export const files: Record<string, ArrayBuffer>;
}

declare module 'cloudflare:workers' {
  export const env: { ASSETS: { fetch(url: string): Promise<Response> } };
}

declare module 'atlas:strongs' {
  const entries: Record<string, { derivation?: string; strongs_def?: string; kjv_def?: string }>;
  export default entries;
}

declare module 'atlas:footnotes' {
  const byVerse: Record<string, string[]>;
  export default byVerse;
}

// The Places panel's own reading of its data (web/src/ui/extras/real-map).
// Declared here, because its type imports lead into the site's interface code.
declare module 'atlas:places' {
  export type Site = [lon: number, lat: number, confidence: number, name: string];
  export type Reading = [string, number, 0 | 1, string];
  export interface PlacesFile {
    kinds: string[];
    places: unknown[];
  }
  export interface PlaceInfo {
    row: { readonly 4: Site[]; readonly 5: 0 | Reading };
    kind: string;
    line: string;
    label: string | null;
    best: Site | undefined;
    score: number;
    area: boolean;
  }
  export function info(f: PlacesFile, place: number): PlaceInfo | null;
  export function sureLine(f: PlacesFile, place: number): string;
  export function readingLine(r: Reading): string;
  export function coords(s: Site): string;
  export function inHundred(score: number): string;
  export function tieWords(bits: number): string;
}

declare module 'atlas:place-index' {
  export interface Mention {
    place: number;
    name: string;
  }
  export interface Data {
    names: string[];
    aka: Map<number, string[]>;
    byVerse: Map<number, Mention[]>;
    versesOf: number[][];
  }
  export function decodeIndex(f: unknown, verses: number): Data;
}

interface ImportMeta {
  readonly env: { readonly BASE_URL: string };
}
