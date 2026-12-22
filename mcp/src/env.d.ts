// What build.mjs supplies: the engine as bytes, Strong's dictionaries, and Vite's base address.
declare module '*.wasm' {
  const bytes: Uint8Array<ArrayBuffer>;
  export default bytes;
}

declare module 'atlas:strongs' {
  const entries: Record<string, { derivation?: string; strongs_def?: string; kjv_def?: string }>;
  export default entries;
}

interface ImportMeta {
  readonly env: { readonly BASE_URL: string };
}
