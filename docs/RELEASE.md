# ₹0 setup and release gates

No cloud service is provisioned by this repository. The original Android package is com.example.chat_app. Preserve that package and its signing certificate. The Flutter package name remains chat_app for source compatibility. User-facing branding is ChatX.

## Free services

| Service | Target spend | Capacity and failure mode |
| --- | --- | --- |
| [Firebase Spark](https://firebase.google.com/pricing) | ₹0 | Standard Firestore has 50,000 document reads and 20,000 writes per day in the published allowance. Two writes per send already limit capacity to at most 10,000 sends per day before receipts, accounts, rules reads, signaling and other operations. Quota exhaustion can stop messaging. |
| Firebase Auth and [FCM](https://firebase.google.com/docs/cloud-messaging/send/v1-api) | ₹0 | Email/password and optional Google sign-in. No phone verification. Push uses a trusted sender. Notification failure does not roll back a sent message. |
| [Supabase Free](https://supabase.com/pricing) | ₹0 | Published allowances include 1 GB storage, 5 GB egress and 500,000 Edge invocations. Other projects can share organization limits. Free projects can pause. Text chat does not require Supabase. |
| [Direct WebRTC](https://webrtc.org/getting-started/turn-server) | ₹0 | STUN, no paid TURN or SFU. Personal connectivity and mobile data use still apply. Do not promise coverage on restricted networks. |
| Verification | ₹0 | Local commands, plus optional public-repository GitHub Actions on standard Linux runners. No purchase, self-hosted server or private-runner allowance required. No store submission. |

Recheck provider allowances before activation. Stay on Spark and Free. Stop if asked for billing, a payment card, a temporary credit, an upgrade or overages. Do not attach a billing account. Free quota is a service ceiling. It cannot guarantee availability or cover unrelated charges on an existing paid account.

### Internal guardrails

Uploads are limited to 4 MiB each. Reservation counters allow 32 MiB per account and 800 MiB globally over the life of a fresh dedicated bucket. Downloads pessimistically reserve 4 MiB each against 2 billion bytes per UTC month, leaving headroom for traffic through storage and the function. Operations are limited to 350 per account and 3,000 across the project per UTC day. These counters do not meter provider overhead, invalid requests, database traffic or other projects. A failed upload can consume a reservation. Failure closes the media path. Only reconcile counters after matching actual objects and in-flight transfers. Never enable overages to restore service.

## Staging before live use

1. Use the local emulators first. Do not point tests at production. Keep existing project chatapp-54f8b and its current authentication users. Only Android and web have Firebase options in the original repository.
2. Review the existing production rules, export a recoverable copy using approved tooling and inventory legacy chat IDs. Rehearse the rollout with synthetic accounts. The stricter rules reject old clients that submit separate writes or enumerate private user documents. Coordinate the app upgrade and rules change. Do not deploy to the live database from CI.
3. For an approved staging project, enable email/password. Google requires provider configuration, authorized web domains, Android signing fingerprints and the matching OAuth client in google-services.json. Set GOOGLE_ENABLED=true as a Dart define for configured Android builds. Register Play Integrity for Android before setting APP_CHECK=true. Verify legitimate traffic before requiring attestation. The external media endpoint verifies Firebase Auth separately and does not enforce App Check.
4. Review firestore.rules and firestore.indexes.json in the emulator, then deploy only to an approved target. Wait for indexes to become ready. The provided storage.rules denies all Firebase Storage access. The app does not require provisioning a Firebase bucket. Do not enable Firebase Storage or Functions.
5. For media, use a **dedicated** Supabase Free project. Never reuse another application's bucket or secrets. Review and apply supabase/migrations/202612280001_private_chatx.sql only in that project. Verify anonymous and authenticated clients cannot select objects, list device tokens or change reservations. The bucket stays private. Firebase Auth remains the sole user login.
6. Review supabase/functions/chatx/index.ts before deploying the chatx function. Its project must match the Firebase project used for identity and Firestore. Gateway Supabase JWT verification is disabled for this one function because it explicitly verifies Firebase JWTs. Keep this verification intact. Use the platform's server-only SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY. Media works independently of the FCM service account. For push, add FCM_SERVICE_ACCOUNT as a server secret containing JSON for a dedicated restricted service account with permission to send FCM messages and read the required Firestore preferences. Never embed this JSON, a private key or the service-role key in Dart, Gradle, Git or a URL.
7. Set CHATX_EDGE_URL at build time to the HTTPS function endpoint. Confirm the host belongs to the approved project before sending it a Firebase token. A typical URL ends in /functions/v1/chatx. Android users can then opt in from Settings. Omit this define for text-only operation. Consider scheduling chatx_housekeeping() in the same free project for expired event, usage and inactive token rows. Media cleanup requires a separate reviewed job.
8. CHATX_STUN optionally overrides the default STUN URI. The client does not use a TURN server. A reliable relay requires access to suitable infrastructure with bandwidth. Long-lived relay credentials must never ship in a binary. If none is available, retain direct calls and publish the limitations.

## Optional migration

Profile onboarding reserves a username and creates a public projection on the first upgraded sign-in. Existing private account records stay untouched. A legacy contact may appear as a short member ID until that person signs in.

The optional backfill inspects up to 100 rooms by default and caps each run at 1,000. It is a small-project repair tool. Use MAX_ROOMS to adjust the scan limit. Unrecognized rooms are skipped for review. For a safe local dry run with emulators already running use the command below.

```bash
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 node rules-tests/backfill.mjs
```

Only the explicit --apply option writes. It fills missing latest-message metadata with a transaction and leaves existing messages intact. It does not reconstruct historical unread counts. Stop on concurrent updates, review mismatches and check remaining free reads before further scans. A live run additionally needs explicit project selection, external admin credentials, a verified backup and owner approval. No live migration ran.

## Release checklist

- [ ] Confirm plan, usage, quota alerts and the absence of billing. Confirm old client rollout and rollback procedures.
- [ ] Pass all checks in the README from a clean checkout. Verify negative rules tests for each new feature.
- [ ] Repeat sign-in, sign-out, account switching, offline restart, multi-device receipts and tablet accessibility on two Android devices.
- [ ] Exercise real storage ACLs, compression, bad content, upload interruptions, quota denials, cleared conversations and group removal. Add a reviewed object retention and deletion job.
- [ ] Exercise Google sign-in, verification links, password changes, App Check, biometric failures, app lock and recovery. Verify notifications when running, backgrounded and terminated. Test call timeouts and denial of camera or microphone permissions.
- [ ] Review rate limits, reporting, abuse handling, incident response, account deletion, data retention and legal notices. Review encryption and key management separately. Do not advertise end-to-end encryption.
- [ ] Use the original signing key from a private external location. Set CHATX_KEYSTORE to its absolute path and provide CHATX_KEY_ALIAS, CHATX_KEY_PASSWORD and CHATX_STORE_PASSWORD through protected environment variables. No signing file is included. Missing values block Android release tasks.
- [ ] Validate Android SDK 36, required NDK, Java 17 and Gradle. Run the commands below with any approved Dart defines, inspect the signing certificate and test an update over an existing build before distribution.

```bash
flutter build apk --release
flutter build appbundle --release
```

Production rollout, publication and any irreversible changes remain separate owner decisions.

## Reproduce the two-browser test

Install Playwright in the test directory without saving it to production dependencies. Start the Auth and Firestore emulators as described in the README. Use a separate terminal for the test-only web build and local server.

```bash
npm install --prefix rules-tests --no-save --package-lock=false playwright
rules-tests/node_modules/.bin/playwright install chromium
flutter build web --release --no-web-resources-cdn -O1 --target tool/emulated.dart --output build/demo
python3 -m http.server 8101 --bind 127.0.0.1 --directory build/demo
```

With these services running, launch the browser test from the repository root.

```bash
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
node rules-tests/web-smoke.cjs
```

The harness seeds two temporary accounts and one conversation in the original schema, signs in through the rendered forms and checks that each user's message becomes visible in the separate recipient window. It allows only the loopback services and the official Firebase browser SDK scripts. CHROMIUM_BIN can point at an installed Chromium executable. LOCAL_FIREBASE_JS can point to a local cache of those official version-matched SDK modules by filename. This workspace used a headless Chromium binary and cached Firebase JS 12.19.0. The harness does not test Google sign-in or mobile permissions.
