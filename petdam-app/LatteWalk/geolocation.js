/* 페이지의 navigator.geolocation을 앱의 위치 측정으로 바꾼다. pet.html은 고치지 않는다. */
(function () {
  "use strict";
  var KEY = "latte-walk-live", lastQueued = /*LAST_QUEUED_TS*/0;
  var watchers = new Map(), nextId = 1;
  function post(m) { window.webkit.messageHandlers.latteWalk.postMessage(m); }
  function live() { try { return JSON.parse(localStorage.getItem(KEY)); } catch (_) { return null; } }

  /* 화면이 꺼진 사이 웹 프로세스가 종료됐더라도 앱은 계속 쟀으므로,
     페이지가 "두 시간 넘게 멈춤"으로 처리하지 않도록 마지막 측정 시각을 알려 준다. */
  if (lastQueued) {
    var t = live();
    if (t && !t.end && !t.pausedAt && t.seen < lastQueued) {
      t.seen = lastQueued;
      try { localStorage.setItem(KEY, JSON.stringify(t)); } catch (_) {}
    }
  }

  /* 페이지의 got()은 점의 시각으로 Date.now()를 쓴다. 점을 넘기는 동안만 측정한 시각을 돌려준다. */
  function at(ts, fn) {
    var real = Date.now;
    Date.now = function () { return ts; };
    try { fn(); } finally { Date.now = real; }
  }

  /* 이미 기록한 점이나 이번 산책 전의 점을 다시 넣지 않기 위한 기준 시각 */
  function floor() {
    var t = live(), m = 0;
    if (!t) return 0;
    m = t.start || 0;
    (t.segs || []).forEach(function (s) { if (s.length) m = Math.max(m, s[s.length - 1][2]); });
    return m;
  }

  var geo = {
    watchPosition: function (ok, err) {
      var id = nextId++;
      watchers.set(id, { ok: ok, err: err });
      post("start");
      return id;
    },
    clearWatch: function (id) {
      if (watchers.delete(id) && !watchers.size) post("stop");
    },
    getCurrentPosition: function (ok, err) {
      var id = geo.watchPosition(function (p) { geo.clearWatch(id); ok(p); }, function (e) { geo.clearWatch(id); if (err) err(e); });
    }
  };
  Object.defineProperty(navigator, "geolocation", { value: geo, configurable: true });

  Object.defineProperty(window, "__latteWalk", { value: {
    /* 처리한 마지막 번호를 돌려준다. 받을 곳이 아직 없으면 0(앱이 계속 보관) */
    deliver: function (points) {
      if (!watchers.size) return 0;
      var min = floor(), done = 0;
      points.forEach(function (p) {
        if (!watchers.size) return;
        done = p.seq;
        if (p.ts <= min) return;
        var pos = { timestamp: p.ts, coords: { latitude: p.lat, longitude: p.lon, accuracy: p.acc,
          altitude: null, altitudeAccuracy: null, heading: null, speed: null } };
        at(p.ts, function () {
          Array.from(watchers.values()).forEach(function (w) { try { w.ok(pos); } catch (e) { console.error(e); } });
        });
      });
      return done;
    },
    fail: function (code) {
      Array.from(watchers.values()).forEach(function (w) {
        if (w.err) w.err({ code: code, message: "", PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
      });
    }
  } });

  /* 추억 책: 웹의 인쇄 창은 앱에서 열리지 않으므로 앱이 PDF로 만든다. */
  window.print = function () { post({ print: document.title }); };

  /* 앱에서는 맞지 않는 안내 문구와, 앱에 필요 없는 뒤로 가기 링크 */
  document.addEventListener("DOMContentLoaded", function () {
    var css = document.createElement("style");
    css.textContent = ".back{display:none}";
    document.head.append(css);
    var h = document.getElementById("trackHint");
    if (!h) return;
    new MutationObserver(function () {
      if (h.textContent.indexOf("화면을 켜 둔 채") === 0) h.textContent = "화면을 꺼도 거리를 계속 잽니다.";
    }).observe(h, { childList: true, characterData: true, subtree: true });
  });
})();
