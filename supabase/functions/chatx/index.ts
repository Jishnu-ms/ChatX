import {
  createRemoteJWKSet,
  importPKCS8,
  jwtVerify,
  SignJWT,
} from "npm:jose@6.3.1";
import { createClient } from "npm:@supabase/supabase-js@2.121.0";
import { alert, cap, detect, eligible, types, valid } from "./policy.ts";

const project = "chatapp-54f8b";
const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);
const keys = createRemoteJWKSet(
  new URL(
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
  ),
);
const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization,content-type",
  "Cache-Control": "no-store",
};
function stop(status: number): never {
  throw new Response(null, { status, headers });
}
const ok = () => new Response(null, { status: 204, headers });
async function reserve(k: string, n: number, limit: number) {
  const { data, error } = await db.rpc("chatx_reserve", { k, n, cap: limit });
  if (error || data !== true) stop(429);
}
let cached: { token: string; until: number } | undefined;
async function oauth() {
  if (cached && cached.until > Date.now()) return cached.token;
  const account = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT")!);
  if (account.project_id !== project) stop(503);
  const url = "https://oauth2.googleapis.com/token";
  const assertion = await new SignJWT({
    scope:
      "https://www.googleapis.com/auth/firebase.messaging https://www.googleapis.com/auth/datastore",
  })
    .setProtectedHeader({ alg: "RS256" }).setIssuer(account.client_email)
    .setAudience(url).setIssuedAt().setExpirationTime("30m")
    .sign(await importPKCS8(account.private_key, "RS256"));
  const result = await fetch(url, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!result.ok) stop(503);
  const token = (await result.json()).access_token;
  cached = { token, until: Date.now() + 1500000 };
  return token as string;
}
async function read(path: string, token: string) {
  const res = await fetch(
    "https://firestore.googleapis.com/v1/projects/" + project +
      "/databases/(default)/documents/" + path,
    { headers: { Authorization: "Bearer " + token } },
  );
  if (res.status === 404) return null;
  if (!res.ok) stop(res.status === 429 ? 429 : 403);
  return (await res.json()).fields;
}
Deno.serve(async (req) => {
  try {
    if (req.method === "OPTIONS") return ok();
    if (req.method !== "POST") stop(405);
    const auth = req.headers.get("authorization") ?? "";
    if (!auth.startsWith("Bearer ")) stop(401);
    const jwt = auth.slice(7);
    const { payload } = await jwtVerify(jwt, keys, {
      issuer: "https://securetoken.google.com/" + project,
      audience: project,
      algorithms: ["RS256"],
      requiredClaims: ["sub", "iat", "exp"],
    }).catch(() => stop(401));
    const uid = payload.sub;
    if (!valid(uid)) stop(401);
    const q = new URL(req.url).searchParams;
    const op = q.get("op"),
      room = q.get("room"),
      id = q.get("id"),
      kind = q.get("kind");
    const day = new Date().toISOString().slice(0, 10);
    await reserve("ops:" + day + ":" + uid, 1, 350);
    await reserve("global:" + day, 1, 3000);
    if (op === "register" || op === "unregister") {
      const token = await req.text();
      if (!/^[\w:-]{20,4096}$/.test(token)) stop(400);
      const devices = db.from("chatx_devices");
      const result = op === "register"
        ? await devices.upsert({
          uid,
          token,
          updated: new Date().toISOString(),
        })
        : await devices.delete().eq("uid", uid).eq("token", token);
      if (result.error) stop(503);
      return ok();
    }
    if (!valid(room) || !valid(id)) stop(400);
    const call = op === "call";
    const parent = await read(call ? "calls/" + room : "chats/" + room, jwt);
    if (!parent) stop(404);
    const members: string[] = parent.users.arrayValue.values.map((
      v: { stringValue: string },
    ) => v.stringValue);
    if (!members.includes(uid)) stop(403);
    const bucket = db.storage.from("chatx");
    if (op === "upload") {
      if (
        !kind || !Object.hasOwn(types, kind) ||
        parent.announce?.booleanValue && parent.owner.stringValue !== uid
      ) stop(403);
      if (Number(req.headers.get("content-length")) > cap) stop(413);
      const reader = req.body?.getReader();
      if (!reader) stop(400);
      const buffer = new Uint8Array(cap);
      let length = 0;
      while (true) {
        const chunk = await reader.read();
        if (chunk.done) break;
        if (length + chunk.value.byteLength > cap) {
          await reader.cancel();
          stop(413);
        }
        buffer.set(chunk.value, length);
        length += chunk.value.byteLength;
      }
      const bytes = buffer.subarray(0, length);
      if (!detect(kind, bytes)) stop(415);
      await reserve("stored:" + uid, bytes.length, 32 * 1024 * 1024);
      await reserve("stored:all", bytes.length, 800 * 1024 * 1024);
      const result = await bucket.upload(room + "/" + uid + "/" + id, bytes, {
        upsert: false,
        contentType: types[kind as keyof typeof types],
      });
      if (result.error) stop(503);
      return ok();
    }
    const msg = call
      ? parent
      : await read("chats/" + room + "/messages/" + id, jwt);
    if (!msg || msg.isDeleted?.booleanValue) stop(404);
    const sender = call ? members[0] : msg.sender.stringValue;
    if (op === "download") {
      if (
        !valid(sender) ||
        msg.object?.stringValue !== room + "/" + sender + "/" + id
      ) stop(403);
      await reserve("traffic:" + day.slice(0, 7), cap, 2_000_000_000);
      const { data, error } = await bucket.download(msg.object.stringValue);
      if (error || !data) stop(404);
      return new Response(data, {
        headers: {
          ...headers,
          "Content-Type": "application/octet-stream",
          "X-Content-Type-Options": "nosniff",
        },
      });
    }
    if (
      (op !== "notify" && !call) || sender !== uid ||
      call && (id !== room || parent.state.stringValue !== "ringing")
    ) stop(403);
    const created = Date.parse(
      (call ? parent.created : msg.timestamp).timestampValue,
    );
    if (
      !Number.isFinite(created) ||
      Date.now() - created > (call ? 45000 : 120000)
    ) stop(403);
    const bearer = await oauth();
    const event = await db.from("chatx_events").insert({
      id: op + ":" + room + ":" + id,
    });
    if (event.error?.code === "23505") return ok();
    if (event.error) stop(503);
    for (const recipient of eligible(members, uid)) {
      const cid = call ? [uid, recipient].sort().join("_") : room;
      const prefs = await read("users/" + recipient + "/prefs/" + cid, bearer);
      if (
        prefs?.mute?.booleanValue ||
        await read("users/" + recipient + "/blocks/" + uid, bearer)
      ) continue;
      const user = await read("users/" + recipient, bearer);
      if (
        user?.push?.booleanValue !== true ||
        user?.focus?.booleanValue && !prefs?.favorite?.booleanValue
      ) continue;
      const { data, error } = await db.from("chatx_devices").select("token").eq(
        "uid",
        recipient,
      ).order("updated", { ascending: false }).limit(5);
      if (error) stop(503);
      for (const { token } of data ?? []) {
        const res = await fetch(
          "https://fcm.googleapis.com/v1/projects/" + project +
            "/messages:send",
          {
            method: "POST",
            headers: {
              Authorization: "Bearer " + bearer,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              message: { token, ...alert(call ? "call" : "chat", room) },
            }),
          },
        );
        if (!res.ok) {
          const body = await res.json();
          if (
            body.error?.details?.some((d: { errorCode?: string }) =>
              d.errorCode === "UNREGISTERED"
            )
          ) {
            await db.from("chatx_devices").delete().eq("uid", recipient).eq(
              "token",
              token,
            );
          } else stop(503);
        }
      }
    }
    return ok();
  } catch (e) {
    return e instanceof Response
      ? e
      : new Response(null, { status: 503, headers });
  }
});
