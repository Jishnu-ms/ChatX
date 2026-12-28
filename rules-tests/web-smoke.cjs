// Run only against the demo entrypoint served on loopback. The two isolated
// browser contexts share no client storage. No live Firebase endpoints allowed.
const { chromium } = require("playwright");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const { randomUUID } = require("node:crypto");

if (
  process.env.FIREBASE_AUTH_EMULATOR_HOST !== "127.0.0.1:9099" ||
  process.env.FIRESTORE_EMULATOR_HOST !== "127.0.0.1:8080"
) {
  throw new Error("Both loopback emulators are required");
}
initializeApp({ projectId: "demo-chatx" });
const db = getFirestore();
const password = randomUUID();

async function account(label) {
  const email = label + randomUUID() + "@example.test";
  const { uid } = await getAuth().createUser({
    email,
    password,
    emailVerified: true,
  });
  await db.doc("profiles/" + uid).set({
    handle: label.toLowerCase(),
    name: label,
    bio: "",
  });
  return { uid, email };
}
async function exercise(browser) {
  const [a, b] = await Promise.all([account("Amy"), account("Ben")]);
  const users = [a.uid, b.uid].sort(),
    room = db.doc("chats/" + users.join("_"));
  await room.set({
    users,
    lastTimestamp: new Date(),
    lastMessage: "Prior message",
  });
  await room.collection("messages").add({
    sender: a.uid,
    receiver: b.uid,
    timestamp: new Date(),
    text: "Prior message",
    isSeen: false,
    isDeleted: false,
  });
  async function start(user) {
    const ctx = await browser.newContext({
      viewport: { width: 410, height: 860 },
    });
    const page = await ctx.newPage();
    await page.route("**/*", async (r) => {
      const u = new URL(r.request().url());
      if (u.hostname === "127.0.0.1") return r.continue();
      if (
        u.origin === "https://www.gstatic.com" &&
        u.pathname.startsWith("/firebasejs/") && r.request().method() === "GET"
      ) {
        if (process.env.LOCAL_FIREBASE_JS) {
          const path = require("node:path");
          return r.fulfill({
            path: path.join(
              process.env.LOCAL_FIREBASE_JS,
              path.basename(u.pathname),
            ),
            contentType: "application/javascript",
            headers: { "access-control-allow-origin": "*" },
          });
        }
        return r.continue();
      }
      return r.abort();
    });
    await page.goto("http://127.0.0.1:8101");
    page.setDefaultTimeout(30000);
    const field = (name) => page.getByRole("textbox", { name });
    await field("Email").waitFor();
    // Keep the emulator notice visible without intercepting composer taps.
    await page.addStyleTag({
      content:
        ".firebase-emulator-warning{pointer-events:none;font-size:10px!important;}",
    });
    await field("Email").click();
    await page.keyboard.type(user.email, { delay: 25 });
    await field("Password").click();
    await page.keyboard.type(password, { delay: 20 });
    await page.getByRole("button", { name: "Sign in", exact: true }).click();
    await page.getByText("Prior message", { exact: false }).first().click();
    await field("Message").waitFor();
    return page;
  }
  const [pa, pb] = await Promise.all([start(a), start(b)]);
  async function send(sender, receiver, text) {
    await sender.getByRole("textbox", { name: "Message" }).click();
    await sender.keyboard.type(text, { delay: 25 });
    await sender.getByRole("button", { name: "Send", exact: true }).click();
    await receiver.getByText(text, { exact: false }).first().waitFor();
  }
  await send(pa, pb, "Message from Amy");
  await send(pb, pa, "Reply from Ben");
  console.log(
    "PASS two browser sessions, legacy thread and bidirectional messaging",
  );
}
async function run() {
  const browser = await chromium.launch({
    headless: true,
    executablePath: process.env.CHROMIUM_BIN || undefined,
  });
  try {
    await exercise(browser);
  } finally {
    await browser.close();
  }
}
run().then(() => process.exit(0), () => {
  console.error(
    "Browser test failed. Check the local entrypoint, SDK assets and emulators.",
  );
  process.exit(1);
});
