// Optional one-time metadata migration. No message, account or profile is changed.
import { initializeApp } from "firebase-admin/app";
import { FieldPath, getFirestore } from "firebase-admin/firestore";
const projectId = process.env.FIRESTORE_EMULATOR_HOST
  ? "demo-chatx"
  : process.env.GCLOUD_PROJECT;
if (!projectId || !["demo-chatx", "chatapp-54f8b"].includes(projectId)) {
  throw Error("Select the expected Firebase project explicitly");
}
const apply = process.argv.includes("--apply");
const db = getFirestore(initializeApp({ projectId }));
const max = Number(process.env.MAX_ROOMS || 100);
if (!Number.isInteger(max) || max < 1 || max > 1000) {
  throw Error("Choose a batch of 1–1000 rooms");
}
let patched = 0, scanned = 0, review = 0, cursor;
while (scanned < max) {
  let q = db.collection("chats").orderBy(FieldPath.documentId()).limit(
    Math.min(25, max - scanned),
  );
  if (cursor) q = q.startAfter(cursor);
  const result = await q.get();
  if (result.empty) break;
  for (const room of result.docs) {
    cursor = room;
    scanned++;
    const c = room.data();
    if (c.lastId || c.owner) continue;
    if (
      !Array.isArray(c.users) || c.users.length !== 2 ||
      [...c.users].sort().join("_") !== room.id
    ) {
      review++;
      continue;
    }
    const last =
      (await room.ref.collection("messages").orderBy("timestamp", "desc").limit(
        1,
      ).get()).docs[0];
    if (
      !last || !c.users.includes(last.get("sender")) ||
      typeof last.get("text") !== "string"
    ) {
      review++;
      continue;
    }
    const summary = {
      lastMessage: last.get("isDeleted") ? "Message deleted" : last.get("text"),
      lastTimestamp: last.get("timestamp"),
      lastId: last.id,
      lastSender: last.get("sender"),
      seq: 0,
    };
    if (apply) {
      await db.runTransaction(async (tx) => {
        const fresh = await tx.get(room.ref), msg = await tx.get(last.ref);
        if (
          !fresh.updateTime.isEqual(room.updateTime) ||
          !msg.updateTime.isEqual(last.updateTime)
        ) throw Error("Concurrent update. Re-run after review.");
        tx.update(room.ref, summary);
      });
    }
    patched++;
  }
}
console.log({ apply, scanned, eligible: patched, review });
