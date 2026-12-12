# REVOLVIX requirements

## Native platforms

- **NAT-01** Ship a resizable, high-DPI Flutter desktop executable and installer for Windows 10 and 11 within dependency support. Support keyboard navigation and media keys, custom title bar, tray and minimize-to-tray, optional startup, monitor changes, drag-and-drop, native context menus, collapsible sidebar, expandable Now Playing, floating mini player and resizable queue. Verify on Windows 10 and 11.
- **NAT-02** Ship an installable Android APK and AAB. Support edge-to-edge and gesture navigation, compact and expanded layouts, predictive back where supported, gestures, widgets, scoped storage, and battery-aware synchronization. Verify on at least a physical phone and an expanded-screen configuration.
- **NAT-03** Android playback uses a background media service, media notifications, lock screen controls, audio focus and Bluetooth/headset controls. Desktop exposes Windows media transport controls.

## Visual system and screens

- **UI-01** Supply an original wordmark, launcher icon and splash. Adapt the public Obsidian visual reference through original layouts and assets. Implement reusable Liquid Glass materials, ambient artwork, refraction, specular edges, gradients, shadows and adaptive quality. Provide reduced motion, focus indicators, sufficient contrast and scalable text.
- **UI-02** Implement splash, onboarding, registration, login and account connection, Home, Search/results, Library, playlists/detail/editor, liked songs, albums/detail, artists/detail, recently played, history, offline library, downloads and local folders.
- **UI-03** Implement podcasts/episode detail, Now Playing, queue, synchronized lyrics, equalizer, visualizer, statistics, connected devices, synchronization settings, appearance, audio, account and About. Handle meaningful loading, empty, offline, permission and error states.

## Providers and account

- **SPT-01** Subject to written approval of the intended product, support Spotify Authorization Code with PKCE, secure refresh, reconnection, scope management and disconnect. Retrieve only supported profile, own and accessible followed playlists, items, likes, albums, history, top tracks/artists, eligible podcast and current playback data. Preserve source attribution and links.
- **SPT-02** Subject to SPT-01, implement capability-aware two-way changes, complete pagination, playlist snapshot comparison, tombstones, manual refresh and automatic refresh at launch, foreground and reconnect. Apply rate limits, exponential retry and configurable feature-specific intervals. A failed or partial scan cannot delete cached entries. Spotify playback and metadata transfers require applicable provider permission.
- **PRV-01** Define independent metadata, search, playlists, track resolution, playback, podcasts, downloads and lyrics interfaces. Support local audio and personal OpenSubsonic shares first. Review channel-specific terms before adding MusicBrainz, Cover Art Archive, YouTube discovery/official embedded playback or other authorized sources.
- **PRV-02** Normalize text and distinguish edit, remix, remaster, cover, live and acoustic recordings. Score recording IDs, artists, title, duration, release and regional availability. Let users confirm uncertain matches and store verified mappings where allowed.
- **ACC-01** Implement independent Supabase email registration, login and recovery, persistent secure sessions, logout, device management, service revocation, export and deletion. Evaluate optional Google login. Anonymous local playback must work without any provider account.
- **PER-01** Base Home on local activity and authorized library data. Provide daypart greetings, resume, recent and frequent plays, playlists, likes, favorites, recently added tracks, downloads, discovery, podcasts and recommendations when applicable. Derive personalization only from sources whose terms allow it.

## Playback, offline and preparation

- **PLY-01** Implement play/pause, seek, previous/next, queue editing, shuffle, repeat one/all, volume, speed, gapless, crossfade, sleep timer and recovery where supported. Validate MP3, AAC, FLAC, WAV, Ogg, Opus and M4A per OS and provider. Unsupported combinations require an actionable error.
- **OFF-01** Import user-selected files using platform storage APIs, extract embedded metadata/artwork, deduplicate by content, index folders, persist track information and play offline. Authorized downloads require queue, progress, retry, pause/resume, verified content integrity, storage selection and usage, Wi-Fi policy and offline playlists. Sync preferences and identifiers. Download a copy on another device only if the source permits it.
- **LYR-01** Support authorized plain and timed lyrics, local LRC files, adjustments, automatic scrolling and readable active-line transitions. Validate usage rights of each network provider.
- **DSP-01** Verify actual audio processing for 10-band equalizer, bass, treble, gain, balance, normalization, ReplayGain and spectrum display on supported sources. Sync presets independently of device audio settings.

## Cross-device data and security

- **SYN-01** Synchronize REVOLVIX playlists/order, likes, favorites, history, queue/cursor, shuffle/repeat, mappings where permitted, download preferences, presets, appearance and statistics. Use SQLite, Supabase PostgreSQL, and PowerSync or a verified equivalent. Verify atomic outbox operations, retry, account boundaries, idempotency, server revisions and conflict handling offline and online.
- **SYN-02** Offer resume and transfer using account-bound devices, stable source identifiers, positions, ordered queue, mode, timestamps and an active-device lease. Receiving devices resolve authorized content locally. Remote controls are optional and require lease and device validation.
- **SEC-01** Enforce HTTPS, scoped authorization, OS secure storage, backend-only secrets, server validation, per-owner RLS, safe file handling, dependency/notice review and credential-safe logging. Test that two users cannot cross-read or cross-write. Document collected, stored, synchronized, exported and deleted data.

## Verification and distribution

- **REL-01** Verify isolated unit tests, widget and golden tests, native playback and platform controls, offline and sync recovery, two physical device handoff, accessibility and security. Profile frame timing and startup on representative hardware, targeting 60 FPS in normal use.
- **REL-02** Produce, install and exercise Windows Setup.exe and Android APK. Build an AAB with the intended signing path. Record hashes, versions, signing state, test evidence, provider limitations and configuration steps. A build alone does not establish installed-device behavior.
