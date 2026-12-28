export const types = {
  image: "image/jpeg",
  voice: "audio/mp4",
  pdf: "application/pdf",
  video: "video/mp4",
} as const;
export const cap = 4 * 1024 * 1024;
export function detect(kind: string, data: Uint8Array) {
  if (data.length < 16 || data.length > cap) return false;
  const tag = (offset: number, n: number) =>
    String.fromCharCode(...data.slice(offset, offset + n));
  switch (kind) {
    case "image":
      return data[0] === 255 && data[1] === 216 && data[2] === 255 &&
        data.at(-2) === 255 && data.at(-1) === 217;
    case "pdf":
      return tag(0, 5) === "%PDF-" &&
        new TextDecoder().decode(data.slice(-1024)).includes("%%EOF");
    case "voice":
    case "video":
      return tag(4, 4) === "ftyp" &&
        ["M4A ", "isom", "mp41", "mp42", "iso2", "avc1"].includes(tag(8, 4));
    default:
      return false;
  }
}
export const valid = (s: unknown): s is string =>
  typeof s === "string" && /^[a-zA-Z0-9_-]{1,145}$/.test(s);
export function eligible(ids: string[], sender: string) {
  if (!ids.includes(sender) || ids.length > 16 || !ids.every(valid)) return [];
  return [...new Set(ids)].filter((id) => id !== sender);
}
export function alert(kind: string, room: string) {
  return {
    notification: {
      title: "ChatX",
      body: kind === "call" ? "Incoming call" : "New message",
    },
    data: { kind, room },
    android: {
      priority: "high",
      notification: { tag: room, icon: "ic_notify", channel_id: "chatx" },
    },
  };
}
