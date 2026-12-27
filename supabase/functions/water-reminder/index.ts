// Water reminders: sends a push notification to every signed-up phone every 2 hours (8 am – 8 pm Hobart).
// Deploy with "Verify JWT" OFF – it checks its own secret (stored in push_config) instead.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "content-type, x-cron-secret" };
const HOURS = [8, 10, 12, 14, 16, 18, 20];
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...cors, "Content-Type": "application/json" } });

async function config() {
  const { data, error } = await sb.from("push_config").select("*").eq("id", 1).single();
  if (error) throw error;
  if (!data.vapid_public) {
    const k = webpush.generateVAPIDKeys();
    await sb.from("push_config").update({ vapid_public: k.publicKey, vapid_private: k.privateKey }).eq("id", 1);
    return { ...data, vapid_public: k.publicKey, vapid_private: k.privateKey };
  }
  return data;
}

function hobart(d = new Date()) {
  const p = Object.fromEntries(new Intl.DateTimeFormat("en-AU", { timeZone: "Australia/Hobart", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", hourCycle: "h23" }).formatToParts(d).map((x) => [x.type, x.value]));
  return { hour: +p.hour, date: `${p.year}-${p.month}-${p.day}` };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const url = new URL(req.url);
    const c = await config();
    if (url.searchParams.has("pub")) return json({ key: c.vapid_public });
    if (req.headers.get("x-cron-secret") !== c.cron_secret) return json({ error: "not allowed" }, 401);

    const { hour, date } = hobart();
    const test = url.searchParams.has("test");
    if (!test && !HOURS.includes(hour)) return json({ skipped: true, hour });

    webpush.setVapidDetails("https://joe1600.github.io/shred-tracker/", c.vapid_public, c.vapid_private);
    const { data: subs } = await sb.from("push_subs").select("*");
    let sent = 0, skipped = 0, removed = 0;
    const byUser: Record<string, { total: number; goal: number; name: string; lastT: number }> = {};
    for (const s of subs ?? []) {
      if (!byUser[s.user_id]) {
        const { data: docs } = await sb.from("docs").select("path,data").eq("user_id", s.user_id).in("path", [`water/${date}`, "meta/water"]);
        const w = docs?.find((d) => d.path === `water/${date}`)?.data ?? { list: [] };
        const m = docs?.find((d) => d.path === "meta/water")?.data ?? {};
        const list = (w.list ?? []) as { ml: number; t: number }[];
        const { data: prof } = await sb.from("profiles").select("name").eq("id", s.user_id).maybeSingle();
        byUser[s.user_id] = { total: list.reduce((a, x) => a + (+x.ml || 0), 0), goal: +m.goal || 4000, name: m.name || prof?.name || "", lastT: list.length ? +list[list.length - 1].t || 0 : 0 };
      }
      const u = byUser[s.user_id];
      if (!test && (u.total >= u.goal || Date.now() - u.lastT < 45 * 60000)) { skipped++; continue; }
      const left = Math.max(0, u.goal - u.total);
      const body = u.total
        ? `${u.name ? u.name + ", y" : "Y"}ou're at ${(u.total / 1000).toFixed(1)} of ${(u.goal / 1000).toFixed(1)} L. ${(left / 1000).toFixed(1)} L to go – time for a glass!`
        : `${u.name ? "Hi " + u.name + "! " : ""}No water logged yet today – start with a glass 💧`;
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify({ title: "Sip time 💧", body, url: "./" }), { TTL: 3600, urgency: "normal" });
        await sb.from("push_subs").update({ last_sent: new Date().toISOString() }).eq("endpoint", s.endpoint);
        sent++;
      } catch (e) {
        const code = (e as { statusCode?: number }).statusCode;
        if (code === 404 || code === 410) { await sb.from("push_subs").delete().eq("endpoint", s.endpoint); removed++; }
      }
    }
    return json({ sent, skipped, removed, hour, date });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
