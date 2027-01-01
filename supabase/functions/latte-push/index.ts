// 라떼 페이지 웹 푸시: 가족 계정의 알림 등록·해제, 시험 알림, 새 사진 알림.
// 비밀 키(LATTE_VAPID_PRIVATE)는 Supabase 비밀 저장소에만 둔다.
import { createClient } from "npm:@supabase/supabase-js@2.95.0";
import webpush from "npm:web-push@3.6.7";
import { type Device, sendApns } from "./apns.ts";

const ORIGIN = "https://eric1147.github.io";
const PAGE = ORIGIN + "/vibe-coding/" + (Deno.env.get("PETDAM_PAGE") || "pet.html") + "#photos"; // 시험용 서버만 값을 둔다
const PUSH_HOSTS = [/^fcm\.googleapis\.com$/, /^web\.push\.apple\.com$/, /\.push\.apple\.com$/, /\.push\.services\.mozilla\.com$/, /\.notify\.windows\.com$/];
const WINDOW_MS = 30 * 60 * 1000;
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
const vapidDetails = { subject: PAGE.split("#")[0], publicKey: Deno.env.get("LATTE_VAPID_PUBLIC")!, privateKey: Deno.env.get("LATTE_VAPID_PRIVATE")! };
const cors = { "Access-Control-Allow-Origin": ORIGIN, "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", "Vary": "Origin" };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const apns = { key: Deno.env.get("PETDAM_APNS_KEY") || "", keyId: Deno.env.get("PETDAM_APNS_KEY_ID") || "", teamId: "Y4A39J83V5", topic: Deno.env.get("PETDAM_APNS_TOPIC") || "io.github.eric1147.lattewalk" };
type Sub = { endpoint: string; user_id: string; p256dh: string; auth: string };

function pushHost(url: string) {
  try { const u = new URL(url); return u.protocol === "https:" && !u.port && PUSH_HOSTS.some((h) => h.test(u.hostname)); } catch { return false; }
}
async function send(subs: Sub[], message: Record<string, string>) {
  let sent = 0;
  await Promise.all(subs.map(async (s) => {
    try {
      const d = webpush.generateRequestDetails({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify(message), { vapidDetails, TTL: 86400, urgency: "normal" });
      const r = await fetch(d.endpoint, { method: "POST", headers: d.headers as HeadersInit, body: d.body as BodyInit, signal: AbortSignal.timeout(10000) });
      if (r.ok) sent++;
      else if (r.status === 404 || r.status === 410) await db.from("latte_push_subscriptions").delete().eq("endpoint", s.endpoint);
      else console.error("push", new URL(s.endpoint).hostname, r.status);
    } catch (e) { console.error("push", (e as Error).name); }
  }));
  return sent;
}

/** 이 사람들의 아이폰 앱으로 보낸다. 여기서 실패해도 웹 알림은 그대로 간다. */
async function sendApp(users: string[], message: Record<string, string>) {
  if (!apns.key || !users.length) return 0;
  try {
    const d = await db.from("petdam_push_devices").select("token,user_id,env").in("user_id", users);
    if (d.error) throw d.error;
    const r = await sendApns(d.data as Device[], message, apns);
    if (r.gone.length) await db.from("petdam_push_devices").delete().in("token", r.gone);
    return r.sent;
  } catch (e) { console.error("apns", (e as Error).message); return 0; }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return reply({ error: "method" }, 405);
  try {
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: { user } } = token ? await db.auth.getUser(token) : { data: { user: null } };
    if (!user) return reply({ error: "login" }, 401);
    const member = await db.rpc("mem_is_member", { p_user: user.id });
    if (member.error) throw member.error;
    if (!member.data) return reply({ error: "member" }, 403);
    const body = await req.json().catch(() => ({}));

    if (body.action === "subscribe") {
      const s = body.subscription, k = s?.keys;
      if (typeof s?.endpoint !== "string" || s.endpoint.length > 2000 || !pushHost(s.endpoint) || !/^[\w-]{80,200}=*$/.test(k?.p256dh || "") || !/^[\w-]{16,100}=*$/.test(k?.auth || "")) return reply({ error: "subscription" }, 400);
      const r = await db.from("latte_push_subscriptions").upsert({ endpoint: s.endpoint, user_id: user.id, p256dh: k.p256dh, auth: k.auth });
      if (r.error) throw r.error;
      return reply({ ok: true });
    }
    if (body.action === "subscribe-ios") {
      const token = String(body.token || "").toLowerCase();
      if (!/^[0-9a-f]{64,200}$/.test(token) || !["production", "sandbox"].includes(body.env)) return reply({ error: "subscription" }, 400);
      const r = await db.from("petdam_push_devices").upsert({ token, user_id: user.id, env: body.env });
      if (r.error) throw r.error;
      return reply({ ok: true });
    }
    if (body.action === "unsubscribe-ios") {
      const r = await db.from("petdam_push_devices").delete().eq("token", String(body.token || "").toLowerCase()).eq("user_id", user.id);
      if (r.error) throw r.error;
      return reply({ ok: true });
    }
    if (body.action === "unsubscribe") {
      const r = await db.from("latte_push_subscriptions").delete().eq("endpoint", String(body.endpoint || "")).eq("user_id", user.id);
      if (r.error) throw r.error;
      return reply({ ok: true });
    }
    if (body.action === "test") {
      const r = await db.from("latte_push_subscriptions").select("*").eq("user_id", user.id).limit(10);
      if (r.error) throw r.error;
      const message = { title: "🐾 펫담 알림 시험", body: "새 사진이 올라오면 이렇게 알려 드릴게요.", url: PAGE };
      const [web, app] = await Promise.all([send(r.data as Sub[], message), sendApp([user.id], message)]);
      return reply({ sent: web + app });
    }
    if (body.action === "notify" && body.pet) {
      // 추억 공간: 이 계정이 그 공간에 지난 알림 뒤 올린 사진·동영상을 세어, 같은 공간의 가족에게만 보낸다.
      const p = await db.from("mem_pets").select("id,name,owner_id,vis").eq("id", String(body.pet)).maybeSingle();
      if (p.error) throw p.error;
      const m = p.data ? await db.from("mem_members").select("user_id").eq("pet_id", p.data.id) : null;
      if (m?.error) throw m.error;
      const family = p.data ? [p.data.owner_id, ...(m!.data ?? []).map((x) => x.user_id)] : [];
      if (!p.data || !family.includes(user.id) || (p.data.vis === "me" && p.data.owner_id !== user.id)) return reply({ error: "pet" }, 403);
      const last = await db.from("latte_push_state").select("last_at").eq("owner_id", user.id).maybeSingle();
      if (last.error) throw last.error;
      const now = new Date(), since = new Date(Math.max(now.getTime() - WINDOW_MS, last.data ? Date.parse(last.data.last_at) : 0)).toISOString();
      const items = await db.from("mem_items").select("media").eq("pet_id", p.data.id).eq("by_id", user.id).is("trashed_at", null).gt("updated_at", since).lte("updated_at", now.toISOString());
      if (items.error) throw items.error;
      const n = items.data.reduce((sum, i) => sum + i.media.length, 0);
      if (!n) return reply({ photos: 0, sent: 0 });
      const mark = await db.from("latte_push_state").upsert({ owner_id: user.id, last_at: now.toISOString() });
      if (mark.error) throw mark.error;
      if (p.data.vis === "me") return reply({ photos: n, sent: 0 });
      const want = await db.from("mem_profiles").select("user_id").in("user_id", family.filter((u) => u !== user.id)).eq("nophoto", false);
      if (want.error) throw want.error;
      const subs = await db.from("latte_push_subscriptions").select("*").in("user_id", want.data.map((x) => x.user_id));
      if (subs.error) throw subs.error;
      const message = { title: `🐾 ${p.data.name}의 새 사진`, body: "새 사진이 올라왔어요", url: `${PAGE.split("#")[0]}#/pet/${p.data.id}/album` };
      const [web, app] = await Promise.all([send(subs.data as Sub[], message), sendApp(want.data.map((x) => x.user_id), message)]);
      return reply({ photos: n, sent: web + app });
    }
    if (body.action === "notify") {
      // 장수는 요청 값을 믿지 않고, 이 계정이 지난 알림 뒤에 실제로 올린 사진을 센다.
      const last = await db.from("latte_push_state").select("last_at").eq("owner_id", user.id).maybeSingle();
      if (last.error) throw last.error;
      const now = new Date(), since = new Date(Math.max(now.getTime() - WINDOW_MS, last.data ? Date.parse(last.data.last_at) : 0)).toISOString();
      const n = await db.from("latte_shared_photos").select("id", { count: "exact", head: true }).eq("owner_id", user.id).gt("created_at", since).lte("created_at", now.toISOString());
      if (n.error) throw n.error;
      if (!n.count) return reply({ photos: 0, sent: 0 });
      const mark = await db.from("latte_push_state").upsert({ owner_id: user.id, last_at: now.toISOString() });
      if (mark.error) throw mark.error;
      const members = await db.from("latte_photo_members").select("user_id").neq("user_id", user.id);
      if (members.error) throw members.error;
      const subs = await db.from("latte_push_subscriptions").select("*").in("user_id", members.data.map((m) => m.user_id));
      if (subs.error) throw subs.error;
      return reply({ photos: n.count, sent: await send(subs.data as Sub[], { title: "🐾 라떼의 새 사진", body: `새 사진 ${n.count}장이 올라왔어요`, url: PAGE }) });
    }
    return reply({ error: "action" }, 400);
  } catch (e) {
    console.error("latte-push", (e as Error).message);
    return reply({ error: "server" }, 500);
  }
});
