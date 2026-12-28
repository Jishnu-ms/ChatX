import { initializeTestEnvironment } from "@firebase/rules-unit-testing";
import {
  collection,
  doc,
  getDocs,
  limit,
  orderBy,
  query,
  setDoc,
  startAfter,
  Timestamp,
  writeBatch,
} from "firebase/firestore";
import assert from "node:assert/strict";
const env = await initializeTestEnvironment({
  projectId: "demo-chatx",
  firestore: { host: "127.0.0.1", port: 8080 },
});
const path = "chats/bench_runner";
const total = 2000;
try {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, path), {
      users: ["bench", "runner"],
      lastTimestamp: Timestamp.now(),
      seq: total,
    });
    for (let start = 0; start < total; start += 250) {
      const batch = writeBatch(db);
      for (let i = start; i < start + 250; i++) {
        batch.set(doc(db, path + "/messages/h" + i), {
          timestamp: Timestamp.fromMillis(1700000000000 + i),
          text: "History " + i,
          sender: i % 2 ? "bench" : "runner",
          kind: "text",
        });
      }
      await batch.commit();
    }
  });
  const client = env.authenticatedContext("runner").firestore();
  const base = query(
    collection(client, path + "/messages"),
    orderBy("timestamp", "desc"),
    limit(40),
  );
  const start = performance.now();
  let page = await getDocs(base);
  const first = performance.now() - start;
  const ids = new Set(page.docs.map((d) => d.id));
  assert.equal(page.docs[0].id, "h1999");
  for (let i = 1; i < 50; i++) {
    page = await getDocs(query(base, startAfter(page.docs.at(-1))));
    for (const entry of page.docs) ids.add(entry.id);
  }
  assert.equal(ids.size, total);
  console.log(
    "PASS 2000 messages in 50 pages. First page " + first.toFixed(0) +
      " ms. Total " + (performance.now() - start).toFixed(0) + " ms.",
  );
} finally {
  await env.cleanup();
}
