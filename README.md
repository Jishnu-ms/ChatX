# ChatX

A Flutter messenger for Android and web, built around the existing Firebase accounts and chat history. This feature branch is a **development build**. It has no billing setup, production deployment or audited end-to-end encryption.

[Feature and verification report](docs/FEATURES.md) · [Architecture](docs/ARCHITECTURE.md) · [Service setup and release gates](docs/RELEASE.md)

| Sign in | Inbox | Conversation |
| --- | --- | --- |
| ![ChatX welcome](docs/screens/welcome.png) | ![Inbox with filters](docs/screens/inbox.png) | ![Dark thread](docs/screens/thread.png) |

Flutter rendered these screens at 390 × 844 logical pixels. The accounts and messages come from the widget tests. Production has no sample data.

## Run locally on Linux

Use Flutter 3.50.4 with Dart 3.14.4, Node 24 and JDK 25 for the current Firebase CLI. Use Java 17 for Android Gradle. A web run also needs Chrome and access to the FlutterFire browser SDK. The default entrypoint points at the original Firebase project, so start with the separate local entrypoint below.

```bash
git clone --branch feature/chatx-spark https://github.com/Jishnu-ms/ChatX.git
cd ChatX
flutter doctor -v
flutter pub get --enforce-lockfile
npm ci --prefix rules-tests --ignore-scripts
rules-tests/node_modules/.bin/firebase emulators:start --only auth,firestore --project demo-chatx
```

In a second terminal, from the repository root, start the web client.

```bash
flutter run -d chrome --target tool/emulated.dart
```

Create two email accounts in separate browser profiles. Choose distinct lowercase handles, then use the compose button and search by at least three characters. Keep the emulators bound to loopback. This entrypoint uses the demo project and local Firebase emulators. Leave the media URL unset for this test.

## Using the app

- Long-press a chat to select it. The menu handles pins, favorites, folders, mute, archive and clear for me. Swipe left to archive.
- Use the bookmark for private notes. The clock lists local schedules and reminders. Keep the app open on that device for timely processing.
- Swipe right to reply. Hold a message to copy, forward text, edit, hide, react, star, pin or set a reminder. A deleted original cannot remove someone else's saved copy.
- Use the conversation menu for search, a yes/no poll, appearance, locking and owner controls. Search works on loaded history. Load earlier pages for older messages.
- Media and Android push require a separate configured service. First send a text to establish membership in a new direct chat. Tap a file to fetch it.
- Calls use direct WebRTC. The app requests microphone and camera access only when required. Some networks cannot connect without a relay.

## Run checks

Run emulator tests in a disposable instance. They clear the local demo database. Stop the interactive emulators first.

```bash
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
flutter test
npm test --prefix rules-tests
node rules-tests/quota.mjs
rules-tests/node_modules/.bin/firebase emulators:exec --only firestore,auth --project demo-chatx \
  "node --test rules-tests/rules.test.mjs && node rules-tests/accounts.mjs && node rules-tests/history.mjs"
flutter build web --release
```

For fresh screenshots use `flutter test --dart-define=CAPTURE=true test/screens_test.dart` with FLUTTER_ROOT pointing to the SDK. The script reads Roboto and Material Icons from the Flutter SDK cache. Only the test process writes the screenshots.

## Budget boundary

Keep Firebase Spark, Supabase Free and direct WebRTC. No paid SMS, Firebase Storage, Cloud Functions, billing account, trials or automatic upgrades are part of this build. Quota exhaustion reduces availability. The app does not provision alternate services or agree to overages. Check the [cost and deployment guide](docs/RELEASE.md) before any live use.
