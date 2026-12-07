// 한걸음 휴대폰 알림(웹 푸시) — C
// Flutter(lib/data/push_web.dart)가 window.hangeoleumPush 를 불러 씀.
// Firebase 설정값은 코드에 없음: 서버 GET /push-config (Render 환경변수)에서 받아서 enable(설정JSON)으로 넘겨줌.
// 결과는 항상 문자열로 돌려줌: "ok:<기기토큰>" / "err:<이유>"  (Dart 쪽에서 한국어 안내로 바꿈)
(function () {
  var FB = "https://www.gstatic.com/firebasejs/10.12.2/";
  var SCOPE = "./push-scope/"; // Flutter 자체 서비스워커와 안 겹치게 따로
  var loading = null;

  function isIOS() {
    return /iPhone|iPad|iPod/.test(navigator.userAgent) ||
      (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  }

  // unsupported / ios-home / default / granted / denied
  function status() {
    if (!window.isSecureContext || !("serviceWorker" in navigator) ||
        !("PushManager" in window) || !("Notification" in window)) {
      return isIOS() ? "ios-home" : "unsupported"; // 아이폰은 '홈 화면에 추가'로 연 앱에서만 됨
    }
    return Notification.permission;
  }

  function script(src) {
    return new Promise(function (ok, fail) {
      var s = document.createElement("script");
      s.src = src;
      s.onload = ok;
      s.onerror = function () { fail(new Error("load")); };
      document.head.appendChild(s);
    });
  }

  function loadFirebase() {
    if (window.firebase && window.firebase.messaging) return Promise.resolve();
    if (!loading) {
      loading = script(FB + "firebase-app-compat.js").then(function () {
        return script(FB + "firebase-messaging-compat.js");
      });
      loading.catch(function () { loading = null; });
    }
    return loading;
  }

  function untilActive(reg) {
    if (reg.active) return Promise.resolve(reg);
    var sw = reg.installing || reg.waiting;
    return new Promise(function (ok) {
      var done = function () { ok(reg); };
      var timer = setTimeout(done, 8000);
      sw.addEventListener("statechange", function () {
        if (sw.state === "activated") { clearTimeout(timer); done(); }
      });
    });
  }

  function register() {
    var url = new URL("push-sw.js", document.baseURI).href;
    var scope = new URL(SCOPE, document.baseURI).href;
    return navigator.serviceWorker.register(url, { scope: scope }).then(untilActive);
  }

  async function enable(cfgJson) {
    try {
      var st = status();
      if (st === "unsupported" || st === "ios-home") return "err:" + st;
      var cfg = JSON.parse(cfgJson || "{}");
      if (!cfg.apiKey || !cfg.vapidKey) return "err:no-config";

      var perm = st === "granted" ? "granted" : await Notification.requestPermission();
      if (perm !== "granted") return "err:denied";

      await loadFirebase();
      var fb = window.firebase;
      var app = fb.apps.length ? fb.app() : fb.initializeApp({
        apiKey: cfg.apiKey,
        projectId: cfg.projectId,
        messagingSenderId: cfg.messagingSenderId,
        appId: cfg.appId,
      });
      var reg = await register();
      var token = await app.messaging().getToken({ vapidKey: cfg.vapidKey, serviceWorkerRegistration: reg });
      return token ? "ok:" + token : "err:no-token";
    } catch (e) {
      console.warn("[한걸음 알림]", e);
      return "err:" + ((e && e.message) || "unknown");
    }
  }

  // 로그아웃할 때: 이 기기 구독 해제 (서버 쪽 토큰 삭제는 Dart가 DELETE /push-tokens 로)
  async function disable() {
    try {
      if (!("serviceWorker" in navigator)) return "ok";
      var reg = await navigator.serviceWorker.getRegistration(new URL(SCOPE, document.baseURI).href);
      if (reg) {
        var sub = await reg.pushManager.getSubscription();
        if (sub) await sub.unsubscribe();
      }
      return "ok";
    } catch (e) {
      return "err:" + ((e && e.message) || "unknown");
    }
  }

  window.hangeoleumPush = { status: status, enable: enable, disable: disable };
})();
