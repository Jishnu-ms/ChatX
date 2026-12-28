# ChatX 1.1 feature and verification report

This branch is suitable for review and isolated testing. It is not ready for general release. No production services, user accounts, conversations or billing configuration were modified during implementation. [PR #1](https://github.com/Jishnu-ms/ChatX/pull/1) merged only the first implementation commit during testing. The verification below covers the subsequent feature branch, including its revised rules. Keep the client and rules at the same revision.

## Implemented and verified

Verification is limited to the specific local checks listed here. Passing a policy test does not certify a production deployment.

| Area | Evidence |
| --- | --- |
| Repository and brand | Feature branch descends from the original main commit. Existing platform identities and Firebase options are preserved. Editable SVG, 1024 PNG, Android adaptive and monochrome assets, notification glyph, web and Apple assets are in the tree. The screenshot tests rendered the branded sign-in, inbox and thread. |
| Flutter checks | Flutter 3.50.4, Dart 3.14.4. Dependency resolution with the offline cache and enforced lockfile, formatting, static analysis, 12 passing Flutter tests and a successful web release build. |
| Widget and model tests | Invalid auth input, switching forms, local lock screen, compact layouts, deleted bubble privacy in three themes, stable direct IDs, note namespace, per-user clear and hide, edits, previews, unread arithmetic, privacy of locked previews and JPEG preparation. Screenshots use synthetic test accounts. |
| Firestore rules | Eight passing emulator tests. Atomic writes and replay rejection, anonymous and outsider denials, receiver-only receipts, edit ownership, unauthorized deletions, private preferences, bounded directory, unique handle claim, offline replay, group owner controls, blocking, notes, media path binding, call answer ownership, old room compatibility and poll vote ownership. |
| Two-account integration | Two independent Firebase client instances created real emulator accounts, exchanged messages, switched accounts and confirmed access denial to the previous user's private preferences. The status audience query returned the expected entry. These clients did not exercise Android hardware or the production service. |
| Flutter web integration | Two isolated Chromium contexts signed in with separate emulator accounts, opened the seeded legacy conversation and exchanged messages in both directions through the actual UI. The [receiver screenshot](screens/emulator.png) shows the reply and check marks. The emulator warning was styled to keep it from covering the composer. No live accounts were used. |
| Performance sample | In a local emulator run, 20 concurrent sends from two clients completed in 934 ms. The parent counter, own counts and latest preview matched. With 2,000 synthetic messages the first 40-row page took 284 ms and all 50 pages took 2,704 ms. There were 2,000 unique IDs. Single runs include local SDK and emulator overhead. They do not measure rendering speed or production capacity. |
| Backend checks | The Edge Function passed Deno type checking with locally installed dependencies. Two Node tests passed for signature and size guards, path rejection, recipient selection and privacy of notification payloads. A PGlite test applied SQL to a local storage schema stub and exercised client denials and service-only quota reservations. A dry run scanned seven emulator rooms and identified one legacy preview to repair. |

## Implemented but unverified

The following paths have source code. Device behavior, resilience and complete end-to-end operation remain unverified.

| Area | Scope and limits |
| --- | --- |
| Navigation and visual system | Four destinations, adaptive two-pane chat, light, dark, system and AMOLED choices, four accents, localized navigation labels in English, Malayalam and Hindi, Material localization, animated mark, themed fields, empty states and selection haptics. Native launch and icon rendering need platform review. |
| Account and discovery | Existing account onboarding, private email, display name, permanent username, bio, password visibility and length hints, search by prefix with 15-result pages, QR username display, password change, sign-out, device authentication, blocking and report submission. Profile QR encodes text, not an invitation link. |
| Organization | Pins, archive swipe, multi-chat selection, favorites, notification mute, folder filters and assignment, private notes, latest-message search, star, personal message pin, per-chat lock, bubble accent and font-size toggle. |
| Conversations | Optimistic SDK writes, failed-send retry while open, server timestamps, date separators, scroll to latest, swipe reply, quote preview, tap a mounted original, reactions, copy, forward text, edit, tombstone, private hiding, HTTPS link confirmation, secure local drafts and loaded-history search by text, media, PDF, links, own messages and stars. Older snapshot pages can be stale until reopened. |
| Groups | Up to 16 members, one owner, naming, member addition/removal, leaving, transfer, owner-only announcements, yes/no polls, group chat search and notification preferences. Added members can see the group's history. |
| Updates | Text only, four colors, explicit audience selected from loaded direct chats, swipe viewer, timed progression, deletion by author and a 24-hour rule cutoff. Refresh fetches a bounded recent window. Expiration does not physically erase stored records. |
| Productivity | Foreground scheduling of typed text with stable IDs, retry and cancellation before processing. Local in-app reminders open the chat. The device must reopen ChatX to process delayed tasks. No scheduling service or background alarm is promised. |
| Voice and media UI | Camera and multiple photos, HD preset, compressed JPEG, MP4, PDF, captions from the composer, on-demand download, zoom, document preview, video controls, voice recording, amplitude meter, discard, pause, resume, preview, seek and playback speed. Audio and video viewing require native support. Transfers have busy indicators and basic error handling. |
| Calls | Direct one-to-one WebRTC audio and video, STUN, call invitations, answer/decline, history, microphone, speaker, camera switching, elapsed time, disconnect handling and timeout. No two-device media test has confirmed successful calls. |
| Delivery tooling | Public-repository CI configuration for analysis, tests, web release compilation, debug APK builds and emulator tests. No hosted CI run or distribution signing was verified. |

## Requires external configuration

| Area | Required action before use |
| --- | --- |
| Firebase | Review the additive migration, deploy approved rules and indexes in coordination with the upgraded client and validate providers. The app retains original Android and web options. Other targets need their own registration and plugin checks. |
| Authentication | Configure Google OAuth, sign-in fingerprints and authorized domains. Test real verification and reset emails. Android App Check activation is an opt-in build flag and needs Play Integrity registration. |
| Supabase | Dedicated Free project, private bucket and policies from the SQL migration, reviewed function and endpoint define. Real upload, storage access, network interruption and quota exhaustion tests are pending. |
| Push | FCM sender secret on the trusted backend, platform permission and token registration. The receiver implements Android foreground alerts, system background notifications, initial/opened message routing, per-conversation tags, channel, token refresh and cleanup, up to five recent devices, opt-in, mute and focus. Background delivery, stale-token behavior and terminated launches must be tested with actual devices. |
| Release packaging | Both Android release commands stopped because no Android SDK was installed. The original distribution keystore and protected signing variables are required. No APK or AAB is supplied. No live deployment or publication occurred. |

## Pending implementation

| Area | Remaining work |
| --- | --- |
| Security and accounts | Audited end-to-end messaging and encrypted media, key lifecycle, device verification, multi-device trust, linked-device management, safe account erasure, profile photos, broad privacy controls, comprehensive abuse prevention, moderation and independent security assessment. App and chat locks protect the UI only. Firestore and the media backend can read stored content. |
| UX and messaging | Full translations, accessibility audit, richer custom iconography and animations, draft previews, true global history search, presence, last seen, typing, delivery receipts, multi-message selection, complete message info, disappearing messages, date jump, unread separator, rich formatting, sticker packs, safe rich previews, granular search filters, wallpapers, custom sounds and shortcut configuration. |
| Media and voice | General file/audio import, contact and GPS sharing, byte-level transfer progress, resumable upload and cancellation, full gallery and storage controls, configurable automatic downloads, view once, hold/slide recording gestures, waveform history, sequential playback, background audio, media scanning and abandoned-object cleanup. |
| Groups and updates | Multiple administrators, descriptions, photos, invitation links and QR joins, requests and approvals, mentions, shared pinned announcements, communities, photo/video stories, captions, status replies and reactions, viewer lists, muted updates and physical retention jobs. |
| Notifications and reliability | Durable trusted push dispatch, notification quick replies and mark-read actions, native incoming call service, missed-call alerts, group calling, relay service, picture-in-picture, quality indicators, reliable background calling, timed focus and guaranteed background schedules. Direct STUN-only calls can fail. |
| Settings and operations | Export, backup and restore, help and support, published terms and privacy policy, crash reporting with consent, Android device acceptance testing, larger load tests, memory and battery profiling, retention, recovery and incident response. |

Paid phone OTP, paid overages, Firebase Blaze, trial-only features and paid calling infrastructure are intentionally excluded from the ₹0 design.
