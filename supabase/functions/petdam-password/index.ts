// 펫담 임시 비밀번호. 확인 번호 메일은 쓰지 않는다.
//  ask   : 로그인 전. 가입한 이메일로만 보낸다. 화면에는 계정이 있는지도 알려 주지 않는다.
//  use   : 받은 임시 비밀번호가 맞으면 그것을 비밀번호로 정한다. 화면이 이어서 로그인한다.
//  issue : 관리자가 회원에게 직접 만들어 준다.
import { createClient } from "npm:@supabase/supabase-js@2.95.0";
import nodemailer from "npm:nodemailer@6.9.16";

const ORIGIN = "https://eric1147.github.io";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
const MAIL = Deno.env.get("PETDAM_MAIL_USER") || "", MAIL_PASS = Deno.env.get("PETDAM_MAIL_PASS") || "";
const cors = { "Access-Control-Allow-Origin": ORIGIN, "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", "Vary": "Origin" };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" } });

// 헷갈리는 글자(0 o 1 l i)를 뺀 31자. 248 이상은 버려 고르게 뽑는다.
const ABC = "abcdefghjkmnpqrstuvwxyz23456789";
function temporary() {
  let s = "";
  while (s.length < 12) for (const n of crypto.getRandomValues(new Uint8Array(24))) if (n < 248 && s.length < 12) s += ABC[n % 31];
  return shape(s);
}
const shape = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, "").replace(/(.{4})(?=.)/g, "$1-");
const hash = async (s: string) => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)))].map((b) => b.toString(16).padStart(2, "0")).join("");
// deno-lint-ignore no-explicit-any
async function must(q: PromiseLike<{ data: any; error: unknown }>) { const r = await q; if (r.error) throw r.error; return r.data; }

async function ask(email: string) {
  const password = temporary();
  const id = await must(db.rpc("petdam_temp_new", { p_email: email, p_hash: await hash(password) }));
  if (!id) return;
  const post = nodemailer.createTransport({ host: "smtp.gmail.com", port: 465, secure: true, auth: { user: MAIL, pass: MAIL_PASS }, connectionTimeout: 15000, socketTimeout: 20000 });
  await post.sendMail({
    from: { name: "펫담", address: MAIL }, to: email, subject: "펫담 임시 비밀번호",
    text: `펫담 임시 비밀번호입니다.\n\n${password}\n\n비밀번호 찾기 화면에 넣으면 로그인됩니다. 10분 안에 한 번만 쓸 수 있습니다.\n로그인한 뒤 ‘비밀번호 바꾸기’에서 새 비밀번호로 바꿔 주세요.\n\n요청하지 않았다면 이 메일을 무시하세요. 지금 비밀번호는 그대로입니다.`,
    html: `<div style="font-family:sans-serif;font-size:16px;line-height:1.6"><p>펫담 임시 비밀번호입니다.</p><p style="font-size:26px;font-weight:700;letter-spacing:1px">${password}</p><p>비밀번호 찾기 화면에 넣으면 로그인됩니다. 10분 안에 한 번만 쓸 수 있습니다.<br>로그인한 뒤 ‘비밀번호 바꾸기’에서 새 비밀번호로 바꿔 주세요.</p><p style="color:#666">요청하지 않았다면 이 메일을 무시하세요. 지금 비밀번호는 그대로입니다.</p></div>`,
  });
  console.log("mail sent", id);
}

async function isAdmin(id: string) {
  const r = await must(db.from("latte_photo_members").select("is_admin").eq("user_id", id).maybeSingle());
  return r?.is_admin === true;
}
async function byEmail(email: string) {
  for (let page = 1; page <= 50; page++) {
    const { users } = await must(db.auth.admin.listUsers({ page, perPage: 200 }));
    const u = users.find((x: { email?: string }) => x.email?.toLowerCase() === email);
    if (u || users.length < 200) return u;
  }
}
async function issue(req: Request, email: string) {
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: { user } } = token ? await db.auth.getUser(token) : { data: { user: null } };
  if (!user) return reply({ error: "login" }, 401);
  if (!await isAdmin(user.id)) return reply({ error: "admin" }, 403);
  const who = await byEmail(email);
  if (!who || !await must(db.rpc("mem_is_member", { p_user: who.id }))) return reply({ error: "none" }, 404);
  if (await isAdmin(who.id)) return reply({ error: "target" }, 403); // 관리자 계정은 본인 것도 여기서 바꿀 수 없다
  const password = temporary();
  await must(db.auth.admin.updateUserById(who.id, { password }));
  console.log("issue", user.id, who.id);
  return reply({ password });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return reply({ error: "method" }, 405);
  try {
    const body = await req.json().catch(() => ({}));
    const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    if (!email || email.length > 200) return reply({ error: "email" }, 400);
    if (body.action === "issue") return await issue(req, email);
    if (body.action === "ask") {
      if (!MAIL || !MAIL_PASS) return reply({ error: "mail" }, 503);
      // 뒤에서 보내서, 걸린 시간으로도 계정이 있는지 알 수 없게 한다
      // @ts-ignore Supabase가 주는 기능
      EdgeRuntime.waitUntil(ask(email).catch((e) => console.error("ask", e.message)));
      return reply({ ok: true });
    }
    if (body.action === "use") {
      const password = shape(String(body.password || "").slice(0, 40));
      const id = await must(db.rpc("petdam_temp_use", { p_email: email, p_hash: await hash(password) }));
      if (!id) return reply({ error: "wrong" }, 400);
      await must(db.auth.admin.updateUserById(id, { password }));
      return reply({ password });
    }
    return reply({ error: "action" }, 400);
  } catch (e) {
    console.error("petdam-password", (e as Error).message);
    return reply({ error: "server" }, 500);
  }
});
