// fge-telemetry.js — 実機の頁の様子を開発の機械へ流し、機械が置いた命令を頁で実行する。bin/fge export-web --telemetry の書き出しだけが頁へ入れる（出す版の頁には無い）。
// 動くのは URL に ?fge=telemetry:<鍵> がある時だけ。鍵と受け手は bin/fge web-serve が作る（使い方・命令の形・安全は docs/live-device.md）。
// 送る物: 機種（UA・画面・GPU の名前）・URL のクエリ（始まりの名前と引数。鍵は除く）・fps・コマの間隔と CPU・描き手・F3 の数・World の 1 行・誤り。
// 送らない物: 入力の中身・保存の中身・cookie。送り先は頁を配った origin の /telemetry だけ。
// WhyNot: 任意の JS を実行する命令（eval）を置かない — 同じ Wi-Fi の誰かが命令を置けた時に、端末の頁を丸ごと動かせてしまう。決まった形の命令だけ。
// WhyNot: 毎コマ送らない — 回線とバッテリーを遊びの方が食う。2 秒ごとの要約と、その間の誤りだけを 3 秒ごとにまとめて送る。
"use strict";
(function () {
  if (typeof fgeSwitches === "undefined" || !fgeSwitches.telemetry) return;
  var key = fgeSwitches.telemetry;
  var q = "k=" + encodeURIComponent(key);
  var sid = Math.random().toString(36).slice(2, 10), seq = 0, startedAt = performance.now();
  var LINE_MAX = 32 * 1024, BODY_MAX = 200 * 1024;
  var enc = typeof TextEncoder === "function" ? new TextEncoder() : null;
  var bytesOf = function (s) { return enc ? enc.encode(s).length : s.length * 3; };

  // ── 頁 → 機械 ──
  var queue = [], failures = 0, off = false, inflight = false;
  // 字の上限（1 行 32 KB）を超えた結果は捨てずに text を切り、truncated を付ける。
  var fit = function (m) {
    var s = JSON.stringify(m);
    if (bytesOf(s) <= LINE_MAX) return s;
    m.truncated = true;
    if (typeof m.text === "string") {
      var room = LINE_MAX - bytesOf(JSON.stringify(Object.assign({}, m, { text: "" }))) - 16;
      var t = m.text;
      while (t.length > 0 && bytesOf(t) > room) t = t.slice(0, Math.floor(t.length * 0.9));
      m.text = t;
    } else { delete m.errors; delete m.f3; delete m.wasm; }
    return JSON.stringify(m);
  };
  var push = function (kind, body) {
    body.k = kind; body.sid = sid; body.n = seq++; body.at = Math.round(performance.now() - startedAt);
    queue.push(fit(body));
    if (queue.length > 400) queue.shift();
  };
  var takeBody = function () {
    var n = 0, size = 0;
    while (n < queue.length && size + queue[n].length + 1 <= BODY_MAX) { size += queue[n].length + 1; n++; }
    return n;
  };
  var flush = function (leaving) {
    if (off || queue.length === 0) return Promise.resolve();
    var n = takeBody();
    var body = queue.slice(0, n).join("\n");
    if (leaving && navigator.sendBeacon) { navigator.sendBeacon("/telemetry?" + q, body); queue.splice(0, n); return Promise.resolve(); }
    if (inflight) return Promise.resolve();
    inflight = true;
    return fetch("/telemetry?" + q, { method: "POST", body: body, headers: { "Content-Type": "text/plain" }, keepalive: body.length < 60000 }).then(function (r) {
      // 404・405・501: 受け手でない（python の http.server など）。粘らずに止める。
      if (r.status === 404 || r.status === 405 || r.status === 501 || r.status === 403) { off = true; console.warn("[fge] telemetry: 受け手が受けない（" + r.status + "）ので止めた。bin/fge web-serve で配る"); return; }
      if (!r.ok) throw new Error("status " + r.status);
      queue.splice(0, n); failures = 0;
    }).catch(function () { failures++; }).then(function () { inflight = false; });
  };
  var sendResult = function (m) { push("result", m); flush(false); };

  var backendName = function () { return window.fgeWebGpuTaken ? "webgpu" : "webgl2"; };
  var withoutKey = function (search) {
    var p = new URLSearchParams(search);
    var words = (p.get("fge") || "").split(",").filter(function (w) { return w && w.toLowerCase().indexOf("telemetry:") !== 0; });
    if (words.length > 0) p.set("fge", words.join(",")); else p.delete("fge");
    return p.toString().replace(/%2C/gi, ",").replace(/%3A/gi, ":");
  };
  var hello = { ua: navigator.userAgent, platform: navigator.platform, screen: screen.width + "x" + screen.height, dpr: devicePixelRatio,
    inner: innerWidth + "x" + innerHeight, cores: navigator.hardwareConcurrency || 0, memoryGb: navigator.deviceMemory || 0,
    net: navigator.connection ? navigator.connection.effectiveType : "", path: location.pathname, query: withoutKey(location.search) };
  try {
    var gl = document.createElement("canvas").getContext("webgl2");
    var dbg = gl && gl.getExtension("WEBGL_debug_renderer_info");
    hello.gl = gl ? (dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER)) : "none";
  } catch (e) { hello.gl = "error"; }
  push("hello", hello);
  if (navigator.gpu) navigator.gpu.requestAdapter().then(function (a) {
    var i = a && a.info || {};
    push("gpu", { webgpu: [i.vendor, i.architecture, i.device, i.description].filter(Boolean).join(" ") || (a ? "adapter" : "no adapter") });
  }, function () {});

  // 起動中の誤り（head の受け皿が溜めた分）を引き取り、以後は直に受ける。
  var errors = [];
  var note = function (text) { if (errors.length < 20) errors.push(String(text).slice(0, 400)); };
  var E = window.fgeTelemetryEarly;
  if (E) { E.list.forEach(note); E.list.length = 0; E.live = note; }
  else {
    window.addEventListener("error", function (e) { note("error: " + (e.error && e.error.stack || e.message)); });
    window.addEventListener("unhandledrejection", function (e) { note("unhandledrejection: " + (e.reason && e.reason.stack || e.reason)); });
  }

  // ── wasm との受け渡し（Flix の App.DevTools.browserWithTelemetry が呼ぶ）──
  // 頁が受けた RemoteDebug の要求は待ち行列に並べ、wasm が 1 コマに 1 件ずつ take する。応答は reply で、いま取り出した 1 件へ返る。
  // WhyNot: 要求の口を 1 枠にしない — 自分で戻す /resume と届いた次の rd がぶつかって片方が消える。
  var reqs = [], current = null, wasmFrame = null, lastDue = 0, resumedWhy = null;
  var enqueue = function (item) { reqs.push(item); return item; };
  var RD_TIMEOUT_MS = 30000;
  var rdItem = function (id, raw, done) {
    var it = { id: id, raw: raw, timer: 0 };
    it.timer = setTimeout(function () {
      var at = reqs.indexOf(it);
      if (at >= 0) reqs.splice(at, 1);
      if (current === it) current = null;
      sendResult({ id: id, op: "rd", ok: false, error: "wasm が 30 秒答えない（頁が裏か、止まった）", hidden: document.hidden });
      if (done) done();
    }, RD_TIMEOUT_MS);
    it.done = done;
    return enqueue(it);
  };
  window.fgeTelemetry = {
    take: function () {
      var it = reqs.shift();
      if (!it) return null;
      current = it.silent ? null : it;
      if (it.onTaken) it.onTaken();
      return it.raw;
    },
    reply: function (text) {
      var it = current; current = null;
      if (!it) return;
      clearTimeout(it.timer);
      if (it.id !== null) {
        var r = { id: it.id, op: "rd", ok: true, text: String(text) };
        if (resumedWhy) { r.resumed = resumedWhy; resumedWhy = null; }
        sendResult(r);
      }
      if (it.done) it.done();
    },
    due: function () { var n = performance.now(); if (n - lastDue < 1000) return false; lastDue = n; return true; },
    frame: function (json) { try { wasmFrame = JSON.parse(json); } catch (e) { note("telemetry frame: " + e); } }
  };

  // ── 機械 → 頁 ──
  // 命令: { id, op: "rd", raw, hold? }  RemoteDebug の要求の字（"GET /state"・"POST /step\n<flow>"・"POST /start?name=…"・"POST /flow\n…"・"POST /resume"）
  //       { id, op: "keys", steps: [{ s: 秒, code?: KeyboardEvent.code }], loop?, measure?: 秒 }  キーの台本を流し、measure 秒のあいだ測る
  //       { id, op: "measure", seconds, diagnostics?: false }  測るだけ（false なら測る間だけ描き手の診断を切る）
  //       { id, op: "reload", query }  頁を query（telemetry の鍵は持ち回す）で開き直す = 始まりの場面・引数・backend を替える
  var measuring = null, stopKeys = null, holdTimer = 0, polls = 0, pollFails = 0, seen = Object.create(null);
  var q95 = function (a, p) { return a.length ? +a[Math.min(a.length - 1, Math.floor(p * a.length))].toFixed(2) : null; };
  var measureFor = function (sec, diagnostics, done) {
    var begin = function () {
      var ring = fgeStats.cpuRing, start = ring.count;
      measuring = { gaps: [], t0: performance.now(), hiddenSeen: document.hidden };
      setTimeout(function () {
        var gaps = measuring.gaps.slice().sort(function (a, b) { return a - b; }), el = (performance.now() - measuring.t0) / 1000;
        var cpu = [];
        for (var i = Math.max(start, ring.count - ring.values.length); i < ring.count; i++) cpu.push(ring.values[i % ring.values.length]);
        cpu.sort(function (a, b) { return a - b; });
        var over = function (x) { return gaps.filter(function (v) { return v > x; }).length; };
        var sum = cpu.reduce(function (a, b) { return a + b; }, 0);
        var r = { seconds: +el.toFixed(1), fps: +(gaps.length / el).toFixed(1),
          frames: gaps.length, intervalMedian: q95(gaps, 0.5), intervalP95: q95(gaps, 0.95), intervalP99: q95(gaps, 0.99),
          intervalMax: gaps.length ? +gaps[gaps.length - 1].toFixed(2) : null, over10ms: over(10), over16ms: over(17.5),
          cpuFrames: cpu.length, cpuMedian: q95(cpu, 0.5), cpuP95: q95(cpu, 0.95), cpuP99: q95(cpu, 0.99), cpuMean: cpu.length ? +(sum / cpu.length).toFixed(2) : null,
          hidden: document.hidden, hiddenSeen: measuring.hiddenSeen, backend: backendName(), diagnostics: diagnostics, wasm: wasmFrame };
        measuring = null;
        if (!diagnostics) enqueue({ id: null, raw: "FGE diagnostics on", silent: true });
        done(r);
      }, sec * 1000);
    };
    if (diagnostics) { begin(); return; }
    // 診断を切る合図を wasm が取った後に測り始める（切り替えのコマを測りに入れない）。
    enqueue({ id: null, raw: "FGE diagnostics off", silent: true, onTaken: begin });
  };
  var runKeys = function (steps, loop) {
    var i = 0, until = null, held = null, stop = false;
    var ev = function (t, s) { window.dispatchEvent(new KeyboardEvent(t, { key: s.code, code: s.code, bubbles: true })); };
    var f = function (now) {
      if (stop) { if (held) ev("keyup", held); return; }
      if (i >= steps.length) { if (!loop) return; i = 0; }
      var st = steps[i];
      if (until === null) { until = now + st.s * 1000; if (st.code) { ev("keydown", st); held = st; } }
      if (now >= until) { if (held) { ev("keyup", held); held = null; } until = null; i++; }
      requestAnimationFrame(f);
    };
    requestAnimationFrame(f);
    return function () { stop = true; };
  };
  var armHold = function (seconds) {
    clearTimeout(holdTimer); holdTimer = 0;
    if (!(seconds > 0)) return;
    holdTimer = setTimeout(function () { resumedWhy = "hold"; rdItem(null, "POST /resume", null); }, Math.min(seconds, 3600) * 1000);
  };
  var exec = function (cmd) {
    if (cmd.op === "reload") {
      var params = new URLSearchParams(String(cmd.query || "").replace(/^\?/, ""));
      var words = (params.get("fge") || "").split(",").filter(function (w) { return w && w.toLowerCase().indexOf("telemetry:") !== 0; });
      words.push("telemetry:" + key);
      params.set("fge", words.join(","));
      try { sessionStorage.setItem("fgeTelemetryReload", JSON.stringify({ id: cmd.id, op: "reload", query: withoutKey("?" + params.toString()) })); } catch (e) { /* 使えない時は結果が返らない */ }
      location.search = "?" + params.toString().replace(/%2C/gi, ",").replace(/%3A/gi, ":");
      return Promise.resolve();
    }
    if (cmd.op === "keys" || cmd.op === "measure") {
      if (stopKeys) { stopKeys(); stopKeys = null; }
      if (cmd.op === "keys") stopKeys = runKeys(Array.isArray(cmd.steps) ? cmd.steps : [], cmd.loop === true);
      var sec = Math.max(0, Math.min(120, +(cmd.op === "keys" ? cmd.measure : cmd.seconds) || 0));
      if (sec === 0) { sendResult({ id: cmd.id, op: cmd.op, ok: true }); return Promise.resolve(); }
      return new Promise(function (res) {
        measureFor(sec, cmd.diagnostics !== false, function (r) { r.id = cmd.id; r.op = cmd.op; r.ok = true; sendResult(r); res(); });
      });
    }
    if (cmd.op === "rd") {
      var raw = String(cmd.raw || "");
      if (!/^(GET|POST) \//.test(raw) || raw.length > 64 * 1024) { sendResult({ id: cmd.id, op: "rd", ok: false, error: "rd の raw は \"GET /…\" か \"POST /…\" で始まる 64 KB までの字" }); return Promise.resolve(); }
      armHold(0);
      return new Promise(function (res) { rdItem(cmd.id, raw, function () { armHold(+cmd.hold || 0); res(); }); });
    }
    sendResult({ id: cmd.id, op: cmd.op, ok: false, error: "知らない命令" });
    return Promise.resolve();
  };
  // 受け取ったと返す（ack）まで機械は命令を消さない。返せなかった時も、同じ id の命令は 1 度しか実行しない。
  var accept = function (cmd) {
    var ack = fetch("/command/ack?" + q + "&sid=" + sid + "&id=" + encodeURIComponent(cmd.id), { method: "POST" }).catch(function () { /* 機械が戻して再び渡す */ });
    return ack.then(function () {
      if (seen[cmd.id]) return null;
      seen[cmd.id] = true;
      return exec(cmd);
    });
  };
  // 受け手とのつながりが切れた時だけ、止めたままの頁を自分で戻す（AI の 1 手は 60 秒を超えやすいので、時間では戻さない）。
  var onDisconnected = function () { resumedWhy = "disconnected"; rdItem(null, "POST /resume", null); };
  var pollLoop = function () {
    fetch("/command?" + q + "&sid=" + sid + "&hidden=" + (document.hidden ? 1 : 0), { cache: "no-store" }).then(function (r) {
      if (r.status === 204) { pollFails = 0; return null; }
      if (r.status !== 200) throw new Error("status " + r.status);
      pollFails = 0; return r.json();
    }).then(function (cmd) { return cmd ? accept(cmd) : null; })
      .catch(function () {
        if (++pollFails === 3) onDisconnected();
        return new Promise(function (res) { setTimeout(res, pollFails >= 3 ? 5000 : 3000); });
      })
      .then(function () { setTimeout(pollLoop, 200); });
  };
  // reload の結果は読み直した後の頁が返す（直前の頁は消えている）。
  try {
    var done = sessionStorage.getItem("fgeTelemetryReload");
    if (done) { sessionStorage.removeItem("fgeTelemetryReload"); var d = JSON.parse(done); d.ok = true; push("result", d); }
  } catch (e) { /* 読めなければ結果を返さない */ }

  // ── 2 秒ごとの要約 ──
  var frames = 0, since = performance.now(), last = since, worst = 0, mark = 0;
  var tick = function (now) {
    if (measuring) measuring.gaps.push(now - last);
    frames++; worst = Math.max(worst, now - last); last = now;
    if (now - since >= 2000) {
      var ring = fgeStats.cpuRing, cpu = ring.summary(), lag = fgeStats.lagRing.summary();
      var sample = { fps: +(frames * 1000 / (now - since)).toFixed(1), worstGapMs: +worst.toFixed(1), backend: backendName(),
        cpu: cpu.frames ? { median: cpu.median, p95: cpu.p95, max: ring.maxSince(mark) } : null,
        lag: lag.frames ? lag.median : null, hidden: document.hidden };
      if (wasmFrame !== null) sample.wasm = wasmFrame;
      if (resumedWhy === "disconnected") { sample.resumed = resumedWhy; resumedWhy = null; }
      if (errors.length > 0) { sample.errors = errors; errors = []; }
      push("sample", sample);
      mark = ring.count; frames = 0; worst = 0; since = now;
    }
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
  document.addEventListener("visibilitychange", function () { if (measuring && document.hidden) measuring.hiddenSeen = true; if (document.hidden) { push("hidden", {}); flush(true); } });
  setInterval(function () { flush(false); }, 3000);
  addEventListener("pagehide", function () { push("bye", {}); flush(true); });
  // hello を送って受け手に頁（sid）を知らせてから、命令の長い待ちを始める（sid を省いた命令は最後に hello した頁へ渡る）。
  flush(false).then(function () { polls++; pollLoop(); });
})();
