# Web playback verification

23 December 2026 · Windows 11 Pro 10.0.26300 · Chrome 159.0.8154.110 · Node 24.20.0

## Scope

The React web app now lists playable JioSaavn tracks first in online results in All and offers a dedicated JioSaavn filter. Local tracks, server tracks and other provider filters stay available. No Android or Windows Flutter code changed in this task.

The supplied jiosaavnpy 0.1.3 archive declares stream URLs, but its Python implementation derives them from encrypted media fields. The web app instead requests a playback URL from JioSaavn on demand for a song that passes the provider rights check. Local storage contains the stable stream route. Signed URLs stay on the server.

## Running locally

From web-app, run `npm ci`, then `npm run dev`. For the built preview, use `npm run build` followed by `npm run preview -- --host 127.0.0.1 --port 4173`. The Node middleware in server/music.mjs is required. A static dist upload alone will not serve /api/music. For hosted deployments mount the same handler at /api/music behind the site's server and keep the scdl feature local.

For optional SoundCloud originals, install scdl 3.0.9 in a Python environment on PATH with FFmpeg available. This workstation also has a project-local installation in the ignored .tooling/web-scdl environment. The server accepts only same-origin HTTP loopback requests with a single public SoundCloud track link. It runs scdl without the user's config, with --only-original and --no-playlist. Output is limited to 64 MiB. If the original cannot be loaded, the SoundCloud widget is offered.

## Evidence and limits

- Five Node fixture tests cover catalog filtering, video choices, link validation, range responses, CDN validation and cross-origin rejection.
- TypeScript and Vite production build passed. Flutter analysis reported one unrelated avoid_print notice in tool/jiosaavn_fixture_gen.dart at line 20. The relevant build here is the web app.
- Chrome played Tum Hi Ho from JioSaavn. Metadata was 262 seconds, decoded duration was 261.974 seconds and playback advanced after seeking to 160 seconds. A live byte-range probe returned HTTP 206 with bytes 0–63 of 3,190,357.
- Simulated empty search results exposed the alternative picker. Simulated HTTP 404 for Channa Mereya opened the picker with title and artists. YouTube returned real search results. Four sampled videos reported unavailable when embedded, so titles link directly to YouTube and inline playback is optional. Public YouTube page structure and JioSaavn endpoints may change.
- The local scdl request for NASA's Apollo 11 lift-off clip required a registered SoundCloud account. Verified invalid URL rejection and the widget fallback. Original file playback and third-party widget playback remain unverified.
