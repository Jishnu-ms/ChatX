import { readFileSync } from "node:fs";
import { after, test } from "node:test";
import {
  assertFails as denied,
  assertSucceeds as allowed,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection,
  deleteDoc,
  disableNetwork,
  doc,
  enableNetwork,
  getDoc,
  getDocFromCache,
  getDocs,
  increment,
  limit,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from "firebase/firestore";
import assert from "node:assert/strict";
const env = await initializeTestEnvironment({
  projectId: "demo-chatx",
  firestore: {
    host: "127.0.0.1",
    port: 8080,
    rules: readFileSync("firestore.rules", "utf8"),
  },
});
await env.clearFirestore();
after(() => env.cleanup());
const db = (id) => env.authenticatedContext(id).firestore();
const a = db("alice"),
  b = db("bob"),
  c = db("carol"),
  anon = env.unauthenticatedContext().firestore();
const room = "chats/alice_bob",
  path = room + "/messages/",
  mid = "01234567890123456789";
function send(client, id = mid, sender = "alice", chat = room, overrides = {}) {
  const batch = writeBatch(client);
  batch.set(doc(client, chat + "/messages/" + id), {
    sender,
    text: "hello",
    kind: "text",
    timestamp: serverTimestamp(),
  });
  batch.set(doc(client, chat), {
    ...(room === chat ? { users: ["alice", "bob"] } : {}),
    seq: increment(1),
    own: { [sender]: increment(1) },
    lastId: id,
    lastMessage: "hello",
    lastSender: sender,
    lastTimestamp: serverTimestamp(),
    ...overrides,
  }, { merge: true });
  return batch.commit();
}
test("atomic sends, forged previews, replay and membership", async () => {
  await denied(send(a, mid, "alice", room, { lastMessage: "forged" }));
  await denied(send(a, mid, "bob"));
  await denied(send(c));
  await allowed(send(a));
  await denied(send(a));
  await allowed(getDoc(doc(b, path + mid)));
  await denied(getDoc(doc(c, path + mid)));
  await denied(getDoc(doc(anon, room)));
  await denied(getDocs(collection(c, "chats")));
  await allowed(
    getDocs(
      query(
        collection(b, "chats"),
        where("users", "array-contains", "bob"),
        limit(30),
      ),
    ),
  );
  await denied(deleteDoc(doc(a, room)));
  await denied(deleteDoc(doc(a, path + mid)));
  await denied(updateDoc(doc(a, room), { users: ["alice", "carol"] }));
  await denied(
    updateDoc(doc(b, path + mid), {
      text: "edited",
      edited: serverTimestamp(),
    }),
  );
  await denied(
    updateDoc(doc(a, path + mid), {
      text: "edited",
      edited: serverTimestamp(),
    }),
  );
  await allowed(
    updateDoc(doc(b, room), {
      "read.bob": 1,
      "own.bob": 0,
      "seenAt.bob": (await getDoc(doc(b, room))).data().lastTimestamp,
    }),
  );
  await denied(updateDoc(doc(a, room), { "read.bob": 0 }));
  await allowed(updateDoc(doc(a, path + mid), { "reactions.alice": "👍" }));
  await denied(updateDoc(doc(b, path + mid), { "reactions.alice": "😂" }));
  const batch = writeBatch(a);
  batch.update(doc(a, path + mid), {
    text: "edited",
    edited: serverTimestamp(),
  });
  batch.update(doc(a, room), { lastMessage: "edited" });
  await allowed(batch.commit());
});
test("private preferences and profiles", async () => {
  const p = "users/alice/prefs/alice_bob";
  await allowed(setDoc(doc(a, p), { hidden: [mid], clear: serverTimestamp() }));
  await denied(getDoc(doc(b, p)));
  await denied(getDoc(doc(b, "users/alice")));
  await denied(getDocs(query(collection(a, "users"), limit(1))));
  assert.equal((await getDoc(doc(b, path + mid))).data().text, "edited");
  const claim = (client, uid) => {
    const batch = writeBatch(client);
    batch.set(doc(client, "handles/ace"), { uid });
    batch.set(doc(client, "profiles/" + uid), {
      name: "Ace",
      handle: "ace",
      bio: "",
    });
    return batch.commit();
  };
  await allowed(claim(a, "alice"));
  await denied(claim(b, "bob"));
  await denied(updateDoc(doc(a, "profiles/alice"), { email: "private" }));
  await denied(getDocs(collection(b, "profiles")));
  await allowed(getDocs(query(collection(b, "profiles"), limit(15))));
});
test("offline send synchronizes once", async () => {
  await disableNetwork(b);
  const id = "1" + mid.slice(1);
  const pending = send(b, id, "bob");
  assert.equal(
    (await getDocFromCache(doc(b, path + id))).metadata.hasPendingWrites,
    true,
  );
  await enableNetwork(b);
  await allowed(pending);
  assert.equal((await getDoc(doc(a, room))).data().seq, 2);
});
test("group owner controls announcements", async () => {
  const g = "chats/g-" + mid;
  await allowed(
    setDoc(doc(a, g), {
      title: "Study",
      users: ["alice", "bob"],
      owner: "alice",
      announce: true,
      seq: 0,
      lastTimestamp: serverTimestamp(),
    }),
  );
  await denied(send(b, mid, "bob", g));
  await allowed(send(a, mid, "alice", g));
  await denied(updateDoc(doc(b, g), { announce: false }));
  await denied(updateDoc(doc(b, g), { owner: "bob" }));
  await allowed(updateDoc(doc(a, g), { users: ["alice"] }));
  await denied(getDoc(doc(b, g + "/messages/" + mid)));
});
test("block stops messages and new calls", async () => {
  await allowed(setDoc(doc(b, "users/bob/blocks/alice"), { name: "Ace" }));
  await denied(send(a, "2" + mid.slice(1)));
  await denied(
    setDoc(doc(a, "calls/" + mid), {
      users: ["alice", "bob"],
      offer: "test",
      created: serverTimestamp(),
      state: "ringing",
      video: false,
    }),
  );
});
test("private notes, attachment binding and recipient-only call answer", async () => {
  const notes = "chats/n-alice";
  await allowed(send(a, mid, "alice", notes, { users: ["alice"] }));
  await denied(getDoc(doc(b, notes + "/messages/" + mid)));
  const p = "chats/alice_carol", id = "5" + mid.slice(1);
  function attach(object) {
    const batch = writeBatch(a);
    batch.set(doc(a, p + "/messages/" + id), {
      text: "Photo",
      sender: "alice",
      kind: "image",
      timestamp: serverTimestamp(),
      object,
      size: 250,
    });
    batch.set(doc(a, p), {
      users: ["alice", "carol"],
      lastId: id,
      lastTimestamp: serverTimestamp(),
      lastSender: "alice",
      lastMessage: "Photo",
      seq: 1,
      own: { alice: 1 },
    });
    return batch.commit();
  }
  await denied(attach("alice_bob/alice/" + id));
  await allowed(attach("alice_carol/alice/" + id));
  const call = "calls/" + id;
  await allowed(
    setDoc(doc(a, call), {
      users: ["alice", "carol"],
      offer: "test",
      state: "ringing",
      created: serverTimestamp(),
      video: false,
    }),
  );
  await denied(getDoc(doc(b, call)));
  await denied(updateDoc(doc(a, call), { answer: "test", state: "active" }));
  await allowed(updateDoc(doc(c, call), { answer: "test", state: "active" }));
});
test("old direct room keeps its history after first new send", async () => {
  const path = "chats/bob_carol";
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, path), {
      users: ["carol", "bob"],
      lastMessage: "Yesterday",
      lastTimestamp: serverTimestamp(),
    });
    await setDoc(doc(db, path + "/messages/legacy"), {
      sender: "bob",
      receiver: "carol",
      text: "Yesterday",
      timestamp: serverTimestamp(),
      isDeleted: false,
      isSeen: false,
    });
  });
  await allowed(send(c, mid, "carol", path, { users: ["bob", "carol"] }));
  assert.equal(
    (await getDoc(doc(c, path + "/messages/legacy"))).data().text,
    "Yesterday",
  );
  await denied(getDoc(doc(a, path + "/messages/legacy")));
});
test("a vote belongs to its author and poll questions cannot be changed", async () => {
  const chat = "chats/alice_carol",
    id = "6" + mid.slice(1),
    p = chat + "/messages/" + id;
  const batch = writeBatch(c);
  batch.set(doc(c, p), {
    sender: "carol",
    kind: "poll",
    text: "Ready?",
    timestamp: serverTimestamp(),
  });
  batch.set(doc(c, chat), {
    seq: increment(1),
    own: { carol: increment(1) },
    lastId: id,
    lastSender: "carol",
    lastMessage: "Ready?",
    lastTimestamp: serverTimestamp(),
  }, { merge: true });
  await allowed(batch.commit());
  await allowed(updateDoc(doc(a, p), { "votes.alice": "Yes" }));
  await denied(updateDoc(doc(c, p), { "votes.alice": "No" }));
  await denied(updateDoc(doc(c, p), { "votes.carol": "other" }));
  await denied(
    updateDoc(doc(c, p), { text: "Changed", edited: serverTimestamp() }),
  );
});
