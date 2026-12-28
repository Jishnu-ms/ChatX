# Architecture and data compatibility

## Session boundary

The auth stream owns navigation. A UID change replaces the MaterialApp and its navigation stack. Session creates one Store, scoped to the authenticated UID. Profile name futures are cached only in that instance. Local draft and task keys include the UID. Style uses ChangeNotifier with device-level appearance preferences. Firebase Auth retains the login. The app lock is a device-authentication screen, not an encryption layer. Android secure windows reduce screenshot and recents exposure. The OS, a compromised device, a cached database or administrative service access remain separate risks.

## Data model

| Path | Contract |
| --- | --- |
| users/{uid} | Private legacy email, username and notification choices. The client never uses this collection as a directory. |
| profiles/{uid}, handles/{handle} | Display name, handle and bio are readable by signed-in accounts. An atomic claim reserves one permanent handle. Directory queries have a 15-result cap. A determined account can still enumerate profiles. |
| users/{uid}/prefs/{room} | Per-account hidden message IDs, clear watermark, stars, personal pin, mute, filters, appearance and optional lock. |
| users/{uid}/blocks/{peer} | Denies new direct sends and calls in either direction. Blocking is not mutual exclusion from a group or a status audience. |
| chats/{id} | Legacy sorted UID pair, n-UID for private notes, g-autoID for groups. Members, owner, last-message fields and per-member receipt counters. |
| chats/{id}/messages/{mid} | Text, server timestamp, author, optional quoted text, poll, attachment reference and member-keyed reactions. Existing receiver, isSeen, hiddenBy, replyTo and isDeleted values remain readable. |
| calls/{id} | Two participants, SDP offer and answer, media choice, timestamps and state. SDP can contain IP addresses. |
| updates/{id} | Text, color, explicit audience and server creation time. Rules deny reads after 24 hours. Physical cleanup is separate. |
| reports/{id} | Authenticated submissions. No client-side report browsing. Review needs an operator. |

## Writes and reads

The sender allocates one Firestore document ID and queues a batch with the message and summary. Rules bind the documents with getAfter, verify the sender and disallow an existing message ID. The SDK caches local writes for optimistic display. A rejected write exposes a retry in the open chat. Retrying uses the same ID. The in-memory retry UI does not survive every process exit.

Each accepted send increments seq and the sender's own counter. A receipt records the current sequence, the last server timestamp and resets only that reader's own counter. The badge is the difference between the current sequence and the last read sequence, minus the user's own intervening sends. The visible chat coalesces receipts outside widget builds. An open thread at its latest message can acknowledge a whole batch. This does not prove a human read every item. A check indicates a server commit and two indicate a direct-chat read watermark. There is no separate delivered assertion.

The inbox listens to 35 current summaries, private preferences and the latest call. Names are fetched once per session. An active room subscribes to its header, preferences and newest 40 messages. Older pages use document cursors and are snapshots. Reopening refreshes old edits. The preferences listener, long histories, per-room ID arrays and contact cache need more scaling work. Search covers loaded data only. The UI sorts server timestamps and uses document IDs as tie breakers. Pending timestamps can move after synchronization.

Clear for me writes a private server-time cutoff. Delete for me hides an ID. Neither operation removes a shared document or guarantees secure erasure. Sender edits and tombstones use transactions. A sender cannot erase quoted copies, previously downloaded media or forwarded text. The optional backfill repairs latest-message references for old rooms and starts counters at zero. It never rebuilds unread history.

## Media and notifications

The Flutter app calls one Supabase Edge Function over HTTPS using its Firebase ID token. The function checks the project-specific issuer, audience, signature and expiry against Google's signing keys. It reads Firestore with the caller's token to enforce membership. No service key belongs in a client. All direct client access to the dedicated chatx bucket is denied. The function uses service privileges for private objects, deduplication, tokens and quota counters. Download checks require the current room and a live message bound to that room, sender and ID.

The client re-encodes images as JPEG with metadata removal and a 1280 or 2048 pixel long edge. The server checks file signatures, object binding and maximum size. Magic bytes do not establish safety. Document scanning and robust malicious-media handling remain pending. Attachments load on demand. Upload precedes the Firestore write, so a failed or deleted message can leave an inaccessible object. There is no automatic object reclamation yet.

After commit, an optional request asks the backend to notify the other members. The backend derives recipients, checks recent timestamps, sender, mute, blocking, opt-in and focus preferences, limits fan-out and uses FCM HTTP v1. The payload has no message text or sender name. Routing IDs are present. The server removes unregistered tokens. A failed or interrupted request can miss an alert. Deduplication favors avoiding repeat notifications. No durable push queue runs in the background.

## Calling and schedules

Calls exchange complete SDP after ICE gathering. Only the callee can answer. The connected label follows the peer connection state and the timeout stops unsuccessful attempts. A configurable STUN server discovers public candidates. No TURN credentials are bundled. The free implementation has no relay, conferencing server or native background ringing guarantee.

Scheduled text uses a secure-storage task with a preallocated message ID. The active session checks every 30 seconds, checks current server state, then sends or records a retry. Reminders use an in-app alert and open the conversation. Keeping the app closed can delay either action. The device clock is authoritative for local schedules.
