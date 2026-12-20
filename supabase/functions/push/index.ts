// Jeddah Yard — phone notifications that arrive even when the app is closed (Web Push).
// Supabase → Edge Functions → Deploy a new function → name it: push → paste this file → Deploy.
// Then open the function's settings and turn OFF "Verify JWT" (this function checks the sign-in itself).
// No keys to copy: the notification keys are made automatically on the first call and kept in the database.
//
// Actions (POST JSON):
//   {action:"key"}                                   → the public key the app uses to subscribe (anyone)
//   {action:"send", users:["ali",...]|"all", title, body, tag}   → admin only (signed-in admin token)
//   {action:"update"}                                → reads the live page; if its version is newer than the
//                                                      last one announced, tells every user (no secret needed:
//                                                      it can only announce a real new version, once)
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const SITE = "https://orca30th-ai.github.io/jeddah-yard/";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (x: unknown, status = 200) =>
  new Response(JSON.stringify(x), { status, headers: { ...cors, "Content-Type": "application/json" } });

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

async function cfg(id: string) {
  const { data } = await db.from("push_cfg").select("val").eq("id", id).maybeSingle();
  return data?.val as string | undefined;
}
async function setCfg(id: string, val: string) {
  await db.from("push_cfg").upsert({ id, val });
}
async function keys() {
  let pub = await cfg("vapid_public"), priv = await cfg("vapid_private");
  if (!pub || !priv) {
    const k = webpush.generateVAPIDKeys();
    pub = k.publicKey; priv = k.privateKey;
    await setCfg("vapid_public", pub); await setCfg("vapid_private", priv);
  }
  webpush.setVapidDetails("mailto:admin@yard.app", pub, priv);
  return pub;
}

async function sendTo(users: string[] | "all", msg: Record<string, unknown>) {
  await keys();
  let q = db.from("push_subs").select("endpoint, sub, username");
  if (users !== "all") q = q.in("username", users.map((u) => String(u).toLowerCase()));
  const { data, error } = await q;
  if (error) throw error;
  let sent = 0, gone = 0;
  await Promise.all((data || []).map(async (r) => {
    try {
      await webpush.sendNotification(r.sub, JSON.stringify(msg), { TTL: 86400, urgency: "high" });
      sent++;
    } catch (e) {
      const code = (e as { statusCode?: number }).statusCode;
      if (code === 404 || code === 410) { gone++; await db.from("push_subs").delete().eq("endpoint", r.endpoint); }
    }
  }));
  return { sent, gone, devices: (data || []).length };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const b = await req.json().catch(() => ({}));
    if (b.action === "key") return json({ key: await keys() });

    if (b.action === "update") {
      const html = await (await fetch(SITE + "?v=" + Date.now(), { cache: "no-store" })).text();
      const ver = +((html.match(/id="ver"[^>]*>web v(\d+)/) || [])[1] || 0);
      const notes = ((html.match(/<meta name="release-notes" content="([^"]*)"/) || [])[1] || "")
        .replace(/&quot;/g, '"').replace(/&amp;/g, "&");
      const last = +(await cfg("last_version") || 0);
      if (!ver || ver <= last) return json({ ok: true, ver, last, sent: 0, note: "no new version" });
      await setCfg("last_version", String(ver));
      const r = await sendTo("all", { title: `تحديث جديد للنظام — v${ver}`, body: notes || "افتح التطبيق لتحميل التحديث", tag: "azone-upd", go: "upd" });
      return json({ ok: true, ver, ...r });
    }

    if (b.action === "send") {
      const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
      const { data: u } = await db.auth.getUser(jwt);
      if (!u?.user) return json({ error: "sign in first" }, 401);
      const { data: p } = await db.from("profiles").select("role").eq("id", u.user.id).maybeSingle();
      if (p?.role !== "admin") return json({ error: "admin only" }, 403);
      const users = b.users === "all" ? "all" : (Array.isArray(b.users) ? b.users : []);
      if (users !== "all" && !users.length) return json({ error: "no users" }, 400);
      const r = await sendTo(users, { title: String(b.title || "Azone"), body: String(b.body || ""), tag: String(b.tag || "azone"), go: String(b.go || "") });
      return json({ ok: true, ...r });
    }
    return json({ error: "unknown action" }, 400);
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});
