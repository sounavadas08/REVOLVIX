# Roadmap

## Phases

- [ ] **Phase 0** — Environment and provider-policy review
- [ ] **Phase 1** — Design research and original visual identity
- [ ] **Phase 2** — Native foundation
- [ ] **Phase 3** — Liquid Glass
- [ ] **Phase 4** — UI foundation
- [ ] **Phase 5** — Accounts and backend
- [ ] **Phase 6** — Spotify
- [ ] **Phase 7** — Providers and recording matching
- [ ] **Phase 8** — Playback
- [ ] **Phase 9** — Offline music
- [ ] **Phase 10** — Cross-device synchronization
- [ ] **Phase 11** — Advanced music features
- [ ] **Phase 12** — Release validation
- [ ] **Phase 13** — Packaging

### Phase 0: Environment and provider-policy review

Verify Git/GSD, official compatibility, requirements, policy and initial architectural decisions.

### Phase 1: Design research and original visual identity

Record public reference measurements, implement original identity and specify layout and motion.

### Phase 2: Native foundation

Verify Windows and Android runners, local entry point, builds and startup on actual devices.

### Phase 3: Liquid Glass

Implement runtime shader, materials, accessibility controls and measured frame budgets.

### Phase 4: UI foundation

Build functional responsive views and test operation across layout sizes and input methods.

### Phase 5: Accounts and backend

Configure Supabase. Verify secure sessions, migrations, account lifecycle and RLS.

### Phase 6: Spotify

Approval dependent. Verify OAuth, provider capability gating and live sync with an eligible account.

### Phase 7: Providers and recording matching

Complete local/personal sources, provider contracts, recording confidence and manual review.

### Phase 8: Playback

Verify queue, seek, modes, audio focus, native media sessions and codecs on both platforms.

### Phase 9: Offline music

Verify import integrity, indexed folders and an authorized download lifecycle without internet.

### Phase 10: Cross-device synchronization

Verify reconciliation, device lifecycle and handoff across Windows and Android.

### Phase 11: Advanced music features

Verify lyrics, DSP, visualization, history/statistics, podcasts, tray, mini player and widgets.

### Phase 12: Release validation

Verify visual, accessibility, lifecycle, security, performance and offline behavior.

### Phase 13: Packaging

Produce signed or explicitly labeled test artifacts and verify installation, operation and documentation.

The first development slice combines the smallest end-to-end parts of phases 1–4 and 7–9 so native playback and persistence can be tested early. Each phase retains its own exit criteria.
