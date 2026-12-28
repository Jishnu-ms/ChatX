import assert from "node:assert/strict";
import test from "node:test";
import {
  alert,
  cap,
  detect,
  eligible,
  valid,
} from "../supabase/functions/chatx/policy.ts";
test("oversize, forged MIME type and traversal denied", () => {
  assert.equal(detect("pdf", new Uint8Array(cap + 1)), false);
  assert.equal(detect("image", new Uint8Array(32)), false);
  assert.equal(
    detect("pdf", new TextEncoder().encode("%PDF-1.7\nexample\n%%EOF")),
    true,
  );
  assert.equal(valid("../other"), false);
  assert.equal(valid("amy_ben"), true);
});
test("notifications derive recipients from membership, never expose text", () => {
  assert.deepEqual(eligible(["a", "b", "c"], "a"), ["b", "c"]);
  assert.deepEqual(eligible(["a", "b"], "outsider"), []);
  assert.deepEqual(eligible(["a", "../evil"], "a"), []);
  const payload = alert("chat", "amy_ben");
  assert.deepEqual(payload.notification, {
    title: "ChatX",
    body: "New message",
  });
  assert.equal(payload.android.notification.tag, "amy_ben");
});
