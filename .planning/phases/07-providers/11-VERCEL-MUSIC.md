# Vercel music routes

23 December 2026 on Windows 11 Pro x64 build 26300, Node 24.20.0.

The production site served the player but returned HTTP 404 for both Home and Search. The original music middleware ran only in Vite development and preview. For the Vercel project rooted at `web-app`, `vercel.json` routes `/api/music/*` to a Node function in `api/catalog.js` running in Mumbai. It passes GET requests to the shared catalog handler with query parameters and audio byte ranges intact. The local SoundCloud executable stays disabled on the hosted route.

All 19 tests and the Vite production build passed. A local Node server running the Vercel entry point returned four live Home shelves, 15 Rock song results, 12 genre playlists and 27 tracks in the first playlist. A request for the first 64 bytes of its first song returned HTTP 206 and exactly 64 bytes. Catalog results vary over time.

## Production verification

Vercel reported a successful deployment of `dda212f` to [REVOLVIX](https://revolvix.vercel.app/). Chrome 159.0.8154.113 on Windows 11 Pro loaded 45 Home cards with artwork and 12 Rock playlists. Opening the first playlist produced 27 songs. The browser played the first song, advanced past a seek to 45 seconds, displayed 26 upcoming songs, and played the next track. Both streams returned HTTP 206. An artist search returned songs, albums and playlists.
