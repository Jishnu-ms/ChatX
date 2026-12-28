import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const db = new PGlite();
await db.exec(
  "create schema storage; create role anon; create role authenticated; create role service_role; create table storage.buckets (id text primary key,name text, public boolean, file_size_limit bigint,allowed_mime_types text[]);create table storage.objects(bucket_id text);alter table storage.objects enable row level security;",
);
await db.exec(
  readFileSync("supabase/migrations/202612280001_private_chatx.sql", "utf8"),
);
await db.exec("set role authenticated");
await assert.rejects(db.query("select * from public.chatx_devices"));
await assert.rejects(db.query("select public.chatx_reserve('a',3,4)"));
await db.exec("reset role; set role service_role");
assert.equal(
  (await db.query("select public.chatx_reserve('a',3,4) x")).rows[0].x,
  true,
);
assert.equal(
  (await db.query("select public.chatx_reserve('a',3,4) x")).rows[0].x,
  false,
);
console.log(
  "PASS local PostgreSQL schema stub, client denials and service-only quota guard",
);
await db.close();
