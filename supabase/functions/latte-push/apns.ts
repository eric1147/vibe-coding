// 펫담 아이폰 앱 알림(APNs). 키는 Supabase 비밀 저장소에만 둔다.
export type Device = { token: string; user_id: string; env: string };
export type ApnsConfig = { key: string; keyId: string; teamId: string; topic: string };
const HOST: Record<string, string> = { production: "https://api.push.apple.com", sandbox: "https://api.sandbox.push.apple.com" };
const GONE = ["BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered", "ExpiredToken"];
const b64 = (d: Uint8Array | string) => btoa(typeof d === "string" ? d : String.fromCharCode(...d)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

let made: { at: number; jwt: string } | null = null;
export async function token(c: ApnsConfig) {
  // Apple은 20분보다 자주 새로 만들거나 1시간이 지난 토큰을 거절한다.
  if (made && Date.now() - made.at < 40 * 60 * 1000) return made.jwt;
  const der = Uint8Array.from(atob(c.key.replace(/-----[^-]+-----|\\n|\s/g, "")), (x) => x.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const at = Date.now(), head = b64(JSON.stringify({ alg: "ES256", kid: c.keyId })) + "." + b64(JSON.stringify({ iss: c.teamId, iat: Math.floor(at / 1000) }));
  const sign = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(head)));
  made = { at, jwt: head + "." + b64(sign) };
  return made.jwt;
}

/** 보낸 수와, 앱이 지워져 더 쓸 수 없는 기기 번호를 돌려준다. */
export async function sendApns(devices: Device[], m: Record<string, string>, c: ApnsConfig, call: typeof fetch = fetch) {
  let sent = 0;
  const gone: string[] = [];
  if (!devices.length) return { sent, gone };
  const jwt = await token(c);
  const body = JSON.stringify({ aps: { alert: { title: m.title, body: m.body }, sound: "default", "thread-id": "petdam" }, url: m.url });
  await Promise.all(devices.map(async (d) => {
    try {
      const r = await call(`${HOST[d.env]}/3/device/${d.token}`, {
        method: "POST", body, signal: AbortSignal.timeout(10000),
        headers: { authorization: "bearer " + jwt, "apns-topic": c.topic, "apns-push-type": "alert", "apns-priority": "10", "apns-expiration": String(Math.floor(Date.now() / 1000) + 86400) },
      });
      if (r.ok) { sent++; return; }
      const reason = (await r.json().catch(() => ({}))).reason || "";
      if (r.status === 410 || GONE.includes(reason)) gone.push(d.token);
      console.error("apns", d.env, r.status, reason);
    } catch (e) { console.error("apns", (e as Error).name); }
  }));
  return { sent, gone };
}
