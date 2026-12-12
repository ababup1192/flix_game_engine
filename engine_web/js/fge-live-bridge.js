// fge-live-bridge.js — 公開用 Live Editor デモ（bin/fge export-web --with-live-editor）向けの軽量 postMessage ブリッジ。
// 同一 origin の親 iframe からのみ /state・/doc・/scrub・/pause・/resume・/step・/start・/flow を受け付ける（telemetry の HTTP 送信は一切しない）。
"use strict";
(function () {
  if (window.parent === window || window.fgeTelemetry) return;
  var ALLOWED = /^(GET \/state|GET \/starts|GET \/diag|POST \/doc|POST \/scrub|POST \/halt|POST \/resume|POST \/step|POST \/start|POST \/flow)\b/;
  var validRd = function (raw) { return ALLOWED.test(raw) && raw.length <= 512 * 1024; };
  var localReqs = [], localCur = null;
  window.addEventListener("message", function (ev) {
    if (ev.source !== window.parent) return;
    if (ev.origin !== window.location.origin) return;
    var d = ev.data;
    if (!d || d.type !== "fge:demo-rd") return;
    var raw = String(d.raw || "");
    if (!validRd(raw)) return;
    localReqs.push({ id: d.id, raw: raw, origin: ev.origin });
  });
  window.fgeTelemetry = {
    take: function () { var it = localReqs.shift(); if (!it) return null; localCur = it; return it.raw; },
    reply: function (text) {
      var it = localCur; localCur = null;
      if (!it) return;
      try { window.parent.postMessage({ type: "fge:demo-rd-reply", id: it.id, text: String(text) }, it.origin); } catch (e) {}
    },
    due: function () { return false; },
    frame: function () {}
  };
})();
