// Only connects to loopback emulators. Each client owns separate SDK instances.
import assert from "node:assert/strict";
import { deleteApp, initializeApp } from "firebase/app";
import {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth,
  signInWithEmailAndPassword,
  signOut,
} from "firebase/auth";
import {
  collection,
  connectFirestoreEmulator,
  doc,
  getDocFromServer,
  getDocs,
  increment,
  initializeFirestore,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  where,
  writeBatch,
} from "firebase/firestore";
const projectId = "demo-chatx";
const password = crypto.randomUUID();
const clients = [];
async function create(n) {
  const app = initializeApp(
    { projectId, apiKey: "demo-testing-only" },
    "client-" + n,
  );
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const db = initializeFirestore(app, {});
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  const email = crypto.randomUUID() + "@example.test";
  const { user: { uid } } = await createUserWithEmailAndPassword(
    auth,
    email,
    password,
  );
  const client = { app, auth, db, uid, email };
  clients.push(client);
  return client;
}
try {
  const [a, b] = await Promise.all([create(1), create(2)]);
  const users = [a.uid, b.uid].sort(), path = "chats/" + users.join("_");
  async function send({ db, uid }, text) {
    const batch = writeBatch(db),
      message = doc(collection(db, path + "/messages"));
    batch.set(message, {
      text,
      timestamp: serverTimestamp(),
      kind: "text",
      sender: uid,
    });
    batch.set(doc(db, path), {
      users,
      seq: increment(1),
      own: { [uid]: increment(1) },
      lastId: message.id,
      lastSender: uid,
      lastTimestamp: serverTimestamp(),
      lastMessage: text,
    }, { merge: true });
    await batch.commit();
    return message.id;
  }
  const first = await send(a, "Hello");
  assert.equal(
    (await getDocFromServer(doc(b.db, path + "/messages/" + first))).data()
      .text,
    "Hello",
  );
  const started = performance.now();
  await Promise.all(
    Array.from(
      { length: 20 },
      (_, i) => send(i % 2 ? a : b, "Concurrent " + i),
    ),
  );
  const elapsed = performance.now() - started;
  const parent = (await getDocFromServer(doc(a.db, path))).data();
  assert.equal(parent.seq, 21);
  assert.equal(parent.own[a.uid], 11);
  assert.equal(parent.own[b.uid], 10);
  assert.equal(
    (await getDocFromServer(doc(b.db, path + "/messages/" + parent.lastId)))
      .data().text,
    parent.lastMessage,
  );
  const prefs = "users/" + a.uid + "/prefs/inbox";
  await setDoc(doc(a.db, prefs), { hidden: [first] });
  await signOut(a.auth);
  await signInWithEmailAndPassword(a.auth, b.email, password);
  await assert.rejects(getDocFromServer(doc(a.db, prefs)), {
    code: "permission-denied",
  });
  const list = await getDocs(
    query(
      collection(a.db, "chats"),
      where("users", "array-contains", b.uid),
      limit(35),
    ),
  );
  assert.equal(list.size, 1);
  const status = doc(collection(b.db, "updates"));
  await setDoc(status, {
    by: b.uid,
    audience: users,
    created: serverTimestamp(),
    text: "Update",
    color: 1,
  });
  const stories = await getDocs(
    query(
      collection(b.db, "updates"),
      where("audience", "array-contains", b.uid),
      where("created", ">", Timestamp.fromMillis(Date.now() - 86000000)),
      orderBy("created", "desc"),
      limit(40),
    ),
  );
  assert.equal(stories.size, 1);
  console.log(
    "PASS auth, delivery, account switch, status audience. 20 concurrent sends in " +
      elapsed.toFixed(0) + " ms.",
  );
} finally {
  await Promise.all(clients.map((c) => deleteApp(c.app)));
}
