---
phase: 05-accounts-and-backend
plan: "01"
type: execute
wave: 1
depends_on: []
requirements: [ACC-01, SYN-01, SYN-02, SEC-01]
---

# Email accounts and the first cloud sync path

1. Add optional Supabase email accounts with OS-backed session storage, registration, sign-in, email verification, recovery codes and local logout. Keep the anonymous library available through startup, offline operation and account errors.
2. Add authenticated library sync RPCs and a SQLite account projection and outbox for likes and paused resume positions. Enforce idempotency, conflict detection, account isolation and registration of devices.
3. Add foreground and scheduled reconciliation, manual sync, readable status and explicit resume on a matching local copy. Keep source paths and audio bytes on the device.
4. Verify failures, retries, account isolation and two-device model behavior locally. Verify Windows and Android builds. A configured staging Supabase project is required for live Auth and migration verification.
