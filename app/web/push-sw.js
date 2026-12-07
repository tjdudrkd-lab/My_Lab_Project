// 한걸음 휴대폰 알림 서비스워커 — C
// 앱이 꺼져 있어도 서버(D notify.push → Firebase)가 보낸 알림을 휴대폰 알림으로 띄움.
self.addEventListener("install", function () { self.skipWaiting(); });
self.addEventListener("activate", function (e) { e.waitUntil(self.clients.claim()); });

self.addEventListener("push", function (event) {
  var msg = {};
  try { msg = event.data ? event.data.json() : {}; } catch (e) { msg = { notification: { body: event.data && event.data.text() } }; }
  var n = msg.notification || {};
  var d = msg.data || {};
  var title = n.title || d.title || "한걸음";
  var body = n.body || d.body || "새 알림이 왔어요";
  event.waitUntil(self.registration.showNotification(title, {
    body: body,
    icon: "icons/Icon-192.png",
    tag: d.reservation_id ? "hg-" + d.reservation_id + "-" + (d.type || "") : undefined,
    renotify: !!d.reservation_id,
    data: d,
  }));
});

// 알림을 누르면 열려 있는 한걸음 창으로, 없으면 새로 열기
self.addEventListener("notificationclick", function (event) {
  event.notification.close();
  var home = new URL("../", self.registration.scope).href;
  event.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(function (list) {
    for (var i = 0; i < list.length; i++) {
      if (list[i].url.indexOf(home) === 0 && "focus" in list[i]) return list[i].focus();
    }
    return self.clients.openWindow(home);
  }));
});
