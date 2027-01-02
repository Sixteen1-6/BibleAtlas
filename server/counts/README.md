# The counts server

A small Cloudflare Worker with one D1 database. It adds up how Bible Atlas is used and gives the sums to anyone. The site shows them in **Insights**, on its Everyone side, and at `everyversemap.com/insights`.

A site built without `VITE_COUNTS` (this server's address) sends nothing and shows no notice. Insights then has only the reader's own history, which stays in their browser either way.

## What it counts

A browser sends its counts when the page is left: `{"v.John.3.16": 1, "f.search": 2, "s.secs": 40}`.

| Name | What it is |
| --- | --- |
| `v.John.3.16`, `c.John.3` | a verse or chapter opened, once it has been open for 1.2 seconds |
| `t.John.3` | seconds with that chapter on the screen |
| `f.search` | a feature used, however it was reached, by its name in `web/src/data/features.json` |
| `k.share` | a button pressed, by its name in `web/src/ui/insights/buttons.json` |
| `h.lamb`, `w.G0026` | a theme opened, a Hebrew or Greek word studied |
| `s.` | visits, devices that came that day, new devices, seconds in use, seconds listened |
| `d.` `a.` `n.` `l.` `b.` `r.` `o.` `p.` `g.` | visits by kind of device, browser, light or dark, level, translation, where they came from, hour of the day, how the page opened, and country |

It keeps one number for each name in each month, and visits, devices and seconds for each day. Small numbers are shown like any other (Shubhanshu, 2026-12-28).

The averages in Insights (time, verses and buttons in a visit, and how often each button is pressed) are these totals divided by the number of visits. Nothing is averaged per person, because nothing says which visits were the same person's (Shubhanshu, 2026-12-29: "global somehow and not tied to each user").

## What it never has

- **What someone typed.** Shubhanshu, 2026-12-28: "we will not save quesiotns or seraches". A search or a question counts as "used", and a name that is not on the server's lists is dropped, so words cannot get in even if someone sends them.
- **Who it was.** No account, no cookie, and no number for a person or a device. The page itself works out whether a visit is new. Which answer opened in Ask the Bible is not counted, since that would tell the question.
- **Addresses.** Cloudflare's rate limiter sees the address for a minute, to stop one sender sending more than 30 times. The Worker neither stores nor logs it, and request logs are off in `wrangler.jsonc`.
- **Which counts belong together.** Each is a sum of its own, so nobody can tell which country opened which verse.

A reader sees a notice before anything is counted and can say "Don't count me" there, or turn it off later in Insights. A browser that asks not to be tracked (Global Privacy Control or Do Not Track) is not counted, and neither are search engines' readers.

## On your own computer

```
node server/counts/local.mjs                      # http://localhost:8787, in memory; DB=file keeps it
cd web && VITE_COUNTS=http://localhost:8787 npm run dev
node --test server/counts/counts.test.mjs
```

It needs Node 22.13 or later and no packages: `local.mjs` runs the same `worker.mjs` over Node's own SQLite.

## When something is added to the app

- **A button:** give it a line in `web/src/ui/insights/buttons.json`: a name, the words Insights shows, where it is (a CSS selector) and, if needed, how its words begin. The first line that fits counts. Without one it is counted under "Buttons without a name yet". Shubhanshu, 2026-12-29: "I want to see every button being pressed in the app".
- **A feature or panel:** give it a name in `web/src/data/features.json`, and say in `web/src/ui/insights/watch.ts` what tells that it was used. A new extra only needs the name, `x-` and its id.
- **A theme or a button:** then run `node server/counts/lists.mjs`. The tests fail until it has been run.
- **Then put the Worker up again.** Until that is done the server drops the new names.

## Putting it up

It is up since 2026-12-29, on Shubhanshu's Cloudflare account, at `https://atlas-counts.sixteen1-6.workers.dev`. **Ask before creating anything else there or turning on anything paid.** That account holds other projects too. A change to `worker.mjs`, `lists.json` or `features.json` needs step 3 again.

From nothing, on another account:

1. `npx wrangler d1 create atlas-counts`, and put the id it prints in `wrangler.jsonc`.
2. `npx wrangler d1 execute atlas-counts --remote --file server/counts/schema.sql`
3. `npx wrangler deploy -c server/counts/wrangler.jsonc`
4. Set `VITE_COUNTS` to the Worker's address in the build step of `.github/workflows/pages.yml`.

To stop counting, take `VITE_COUNTS` out again: the notice and the Everyone side go with it.

Cloudflare's free plan allows 100,000 requests and 100,000 written rows a day over the whole account. A visit writes about 40 rows, so that is room for about 2,500 visits a day. Past it, that day's further counts are lost and the site itself is not affected.
