# Web device controls and GSAP

23 December 2026 on OG, Windows 11 Pro 10.0.26300 x64.

The player bar opens Connect to a device. Signed-in sessions use the existing revolvix_player protocol for active playback discovery and previous, play, pause and next commands. The web player also receives commands. Discovery polls while the dialog or Account page is open. A track change invalidates delayed responses. Playback stays on the target device.

GSAP animates page changes, the device dialog, queue, lyrics and fullscreen player. System reduced motion, the app's reduced motion setting and performance mode disable these tweens.

The web production build passed, as did all 23 web tests and 10 PGlite sync tests. Chrome 159.0.8154.113 ran two isolated profiles with simulated account RPC responses and a generated WAV. Remote pause and resume changed the actual audio element. Checked guest sign-in navigation, reduced motion, rapid queue close and reopen, fullscreen dismissal and footer hit targets at widths 320, 375, 640, 768, 1024 and 1280 pixels. Live Supabase and native interoperability were not exercised. No deployment was performed.
