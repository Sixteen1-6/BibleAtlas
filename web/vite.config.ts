import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { defineConfig, loadEnv, type Plugin } from 'vite';
import preact from '@preact/preset-vite';
// @ts-expect-error plain ES module without type declarations
import { createEsvHandler } from '../server/esv.mjs';

/** Serves /api/esv in `vite dev` and `vite preview`, with the key from web/.env. */
function esvProxy(apiKey: string | undefined): Plugin {
  const handler = createEsvHandler({ apiKey });
  return {
    name: 'esv-proxy',
    configureServer(server) {
      server.middlewares.use('/api/esv', (req, res) => handler(req, res));
    },
    configurePreviewServer(server) {
      server.middlewares.use('/api/esv', (req, res) => handler(req, res));
    },
  };
}

/** The key web/scripts/ask-meaning.mjs gave the Ask matcher it trained (the
 * prebuild runs it before vite), read from the head of ask/meaning.json. The
 * page puts it in the address of ask/meaning.json and ask/model.bin. Empty if
 * the file is missing. */
function askKey(): string {
  try {
    const file = fileURLToPath(new URL('./public/data/ask/meaning.json', import.meta.url));
    return /^\{"format":\d+,"key":"([0-9a-f]+)"/.exec(readFileSync(file, 'utf8').slice(0, 100))?.[1] ?? '';
  } catch {
    return '';
  }
}

/** The data build's id, from meta.json; empty if the data is not built. */
function buildId(): string {
  try {
    return (JSON.parse(readFileSync(fileURLToPath(new URL('./public/data/meta.json', import.meta.url)), 'utf8')) as { buildId: string }).buildId;
  } catch {
    return '';
  }
}

/** Has the page ask for the data its first screen needs while its script is
 * still on the way, not after: meta.json (picked up in data/atlas.ts), then
 * the files it leads to, and the chapter the address names. The addresses are
 * the ones the app uses, so each file is fetched once. If the data has moved
 * on since this page was built, the app sees that in meta.json and fetches the
 * newer files itself. */
function earlyLoads(): Plugin {
  let base = '/';
  return {
    name: 'early-loads',
    apply: 'build',
    configResolved(c) {
      base = c.base;
    },
    transformIndexHtml(html, ctx) {
      const id = buildId();
      if (!id) return html;
      const data = `${base}data/`;
      const sky = ctx.path.includes('sky');
      const files = ['start.bin', 'lemmas.json', 'themes.json', ...(sky ? ['roots.bin'] : [])];
      const meta = `window.atlasMeta=fetch(${JSON.stringify(`${data}meta.json?t=`)}+Date.now()).then(function(r){return r.ok?r.json():null});window.atlasMeta.catch(function(){});`;
      // A first visit opens on Isaiah 53 (App.tsx, FIRST_VERSE).
      const chapter = `(function(){try{var m=/[#&]v=([1-3]?[A-Za-z]+)\\.(\\d+)\\./.exec(location.hash);if(!m&&(location.hash.length>1||localStorage.getItem('atlas.welcome')==='hidden'))return;var l=document.createElement('link');l.rel='preload';l.as='fetch';l.crossOrigin='anonymous';l.href=${JSON.stringify(`${data}text/`)}+(m?m[1]+'/'+m[2]:'Isa/53')+${JSON.stringify(`.json?v=${id}`)};document.head.appendChild(l)}catch(e){}})();`;
      const links = files.map((f) => `<link rel="preload" as="fetch" crossorigin="anonymous" href="${data}${f}?v=${id}" />`);
      // After the charset, which has to come in the first 1024 bytes.
      return html.replace('<meta charset="UTF-8" />', (m) => [m, `<script>${meta}${sky ? '' : chapter}</script>`, ...links].join('\n    '));
    },
  };
}

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '');
  return {
    plugins: [preact(), earlyLoads(), esvProxy(env.ESV_API_KEY)],
    define: { __ASK_KEY__: JSON.stringify(askKey()) },
    worker: { format: 'es' },
    build: {
      target: 'es2022',
      assetsInlineLimit: 0,
      // The sky page (/sky/) is a page of its own beside the map.
      rollupOptions: { input: { main: fileURLToPath(new URL('./index.html', import.meta.url)), sky: fileURLToPath(new URL('./sky/index.html', import.meta.url)) } },
    },
    server: { port: 5173 },
  };
});
