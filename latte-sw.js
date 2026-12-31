/* 라떼 페이지 알림 전용. 페이지나 사진은 저장(캐시)하지 않는다. */
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));
self.addEventListener("push", e => {
  let d = {};
  try { d = e.data.json() } catch (_) {}
  e.waitUntil(self.registration.showNotification(d.title || "🐾 라떼의 새 사진", {
    body: d.body || "라떼 페이지에서 확인해 보세요.", icon: "img/latte-icon-v2-192.png", tag: "latte-photo", renotify: true, data: d.url
  }));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const home = new URL("pet.html", self.registration.scope).href, to = String(e.notification.data || "");
  const url = to.startsWith(home + "#") ? to : home + "#photos";
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(async list => {
    const c = list.find(c => new URL(c.url).pathname.endsWith("/pet.html"));
    if (c) { await c.focus(); return c.navigate(url).catch(() => {}) }
    return self.clients.openWindow(url);
  }));
});
