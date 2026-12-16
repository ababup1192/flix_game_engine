// fge-telemetry.js — 実機の頁の様子を開発の機械へ流し、機械が置いた命令を頁で実行する。bin/fge export-web --telemetry の書き出しだけが頁へ入れる（出す版の頁には無い）。
// 動くのは URL に ?fge=telemetry:<鍵> がある時だけ。鍵と受け手は bin/fge web-serve が作る（使い方・命令の形・安全は docs/live-device.md）。
// 送る物: 機種（UA・画面・GPU の名前）・URL のクエリ（始まりの名前と引数。鍵は除く）・fps・コマの間隔と CPU・描き手・F3 の数・World の 1 行・誤り。
// 起動の止まりの内訳（k:"startup"）: GL の compile・link・状態の問い合わせ・上げ・最初の draw、WebGPU の module・pipeline・getCompilationInfo の待ち・submit の時間を、コマごとに数えて 1 行で送る（docs/live-device.md）。
// 送らない物: 入力の中身・保存の中身・cookie。送り先は頁を配った origin の /telemetry だけ。
// WhyNot: 任意の JS を実行する命令（eval）を置かない — 同じ Wi-Fi の誰かが命令を置けた時に、端末の頁を丸ごと動かせてしまう。決まった形の命令だけ。
// WhyNot: 起動の内訳を wasm に置かない — 包むのはブラウザの API の呼び出しだけで足りる。頁の JS に閉じれば出す版の wasm・頁は 1 バイトも変わらない。
// WhyNot: 毎コマ送らない — 回線とバッテリーを遊びの方が食う。2 秒ごとの要約と、その間の誤りだけを 3 秒ごとにまとめて送る。
"use strict";
(function () {
  var validRd = function (raw) { return /^(GET|POST) \//.test(raw) && raw.length <= 512 * 1024; };
  if (typeof fgeSwitches === "undefined" || !fgeSwitches.telemetry) {
    // 親エディタの iframe 内で開かれた時は、telemetry 鍵無しでも postMessage 経由の高速 rd 窓口だけ開く
    if (window.parent !== window && !window.fgeTelemetry) {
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
    }
    return;
  }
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
    var supported = gl ? gl.getSupportedExtensions() || [] : [];
    hello.glExt = {};
    ["KHR_parallel_shader_compile", "EXT_color_buffer_float", "EXT_disjoint_timer_query_webgl2", "OES_texture_float_linear", "WEBGL_compressed_texture_astc", "WEBGL_compressed_texture_etc"].forEach(function (n) { hello.glExt[n] = supported.indexOf(n) >= 0; });
    hello.glExtCount = supported.length;
  } catch (e) { hello.gl = "error"; }
  // 頁が頼む描き手（WebGPU を使えず WebGL2 へ戻ったかは sample の backend が実際を言う）。
  hello.backendWanted = typeof fgeWantWebGpu !== "undefined" && fgeWantWebGpu ? "webgpu" : "webgl2";
  push("hello", hello);
  if (navigator.gpu) navigator.gpu.requestAdapter().then(function (a) {
    var i = a && a.info || {};
    push("gpu", { webgpu: [i.vendor, i.architecture, i.device, i.description].filter(Boolean).join(" ") || (a ? "adapter" : "no adapter"),
      features: a && a.features ? Array.from(a.features).sort() : [] });
  }, function () {});

  // ── 起動の止まりの内訳（plans/startup-stall.md 段 0）──
  // ブラウザの API（WebGL2・WebGPU）の呼び出しを包み、コマ（fgeFrameNo）ごとと名前ごとに ms を数える。起動の最初の 300 コマを k:"startup" の 1 行で送る。
  // 列: f コマ番号（0 = 最初のコマの前）・at そのコマが終わった時刻（頁を開いてからの ms）・cpu そのコマの wasm の時間（await の待ちを含む）・
  //     compile（compileShader・linkProgram・createShaderModule・createRenderPipeline の同期の時間）・query（getShaderParameter・getProgramParameter。同期の問い合わせ）・
  //     draw1（program の最初の draw。ドライバが本当の compile を延ばしていればここに出る）・upload（texImage2D 類・bufferData・writeTexture・copyExternalImageToTexture）・
  //     await（getCompilationInfo・createRenderPipelineAsync・requestDevice の「投げてから答えが来るまで」。実行でなく待ち。答えが来たコマに数える）・submit（queue.submit）・n（包んだ呼び出しの数）・
//     pre（1 = 押す前に作った行。押す前に main を回す頁では、押す前と押した後の仕事が f=0 に混ざらないよう、押した時に f=0 の行を閉じて別の行にする）。
  // WhyNot: cpu から await を引いた値を頁で作らない — 待ちは別の API の待ちと重なりうるので、引くのは読む側（tail の要約）が見積もりと断って出す。
  // WhyNot: 重い呼び出しを全部残さない — 0.5 ms 以上の上位 20 本だけ。残りは名前ごとの回数・合計・最大で足りる。
  // WhyNot: draw を毎回測らない — 描く道そのものを重くする。program ごとの最初の 1 回だけ。
  var SU_FRAMES = 300, SU_TOP = 20, SU_BYTES = 26 * 1024;
  var SU_COLS = ["f", "at", "cpu", "compile", "query", "draw1", "upload", "await", "submit", "n", "pre"];
  var SU_AT = { cpu: 2, compile: 3, query: 4, draw1: 5, upload: 6, await: 7, submit: 8 };
  var su = { cats: Object.create(null), rows: [], top: [], sent: false, longTasks: [], longTasksPreTap: [] };
  var suFrame = function () { return typeof fgeFrameNo === "number" ? fgeFrameNo : 0; };
  var suRow = function () {
    var f = suFrame(), r = su.rows[su.rows.length - 1];
    if (!r || r[0] !== f || (r[10] === 1 && suTapped())) { r = [f, Math.round(performance.now()), 0, 0, 0, 0, 0, 0, 0, 0, suTapped() ? 0 : 1]; su.rows.push(r); }
    return r;
  };
  var suTapped = function () { return typeof fgeBootTimes !== "undefined" && fgeBootTimes.tapAt >= 0; };
  var suRec = function (col, name, ms, len) {
    if (su.sent) return;
    var c = su.cats[name] || (su.cats[name] = { n: 0, ms: 0, max: 0, preTapN: 0, preTapMs: 0 });
    c.n++; c.ms += ms; if (ms > c.max) c.max = ms;
    if (!suTapped()) { c.preTapN++; c.preTapMs += ms; }
    var r = suRow(); r[SU_AT[col]] += ms; r[9]++;
    if (ms >= 0.5 && (su.top.length < SU_TOP || ms > su.top[su.top.length - 1].ms)) {
      var e = { name: name, ms: ms, f: r[0], at: Math.round(performance.now()) };
      if (len) e.len = len;
      su.top.push(e); su.top.sort(function (a, b) { return b.ms - a.ms; });
      if (su.top.length > SU_TOP) su.top.pop();
    }
  };
  var lens = typeof WeakMap === "function" && typeof WeakSet === "function" ? { shader: new WeakMap(), program: new WeakMap(), module: new WeakMap(), drawn: new WeakSet() } : null;
  var wrapSync = function (proto, name, col, lenOf) {
    var orig = proto && proto[name];
    if (typeof orig !== "function") return;
    proto[name] = function () {
      var t = performance.now();
      try { return orig.apply(this, arguments); }
      finally { suRec(col, name, performance.now() - t, lenOf ? lenOf(this, arguments) : 0); }
    };
  };
  // 返す Promise はそのまま返す（呼び手の誤りの扱いを変えない）。待ちは settle で数える。
  var wrapAsync = function (proto, name, syncCol, lenOf) {
    var orig = proto && proto[name];
    if (typeof orig !== "function") return;
    proto[name] = function () {
      var t = performance.now(), p, len = lenOf ? lenOf(this, arguments) : 0;
      try { p = orig.apply(this, arguments); }
      finally { if (syncCol) suRec(syncCol, name, performance.now() - t, len); }
      if (p && typeof p.then === "function") { var settle = function () { suRec("await", name + "#wait", performance.now() - t, len); }; p.then(settle, settle); }
      return p;
    };
  };
  if (lens) {
    if (typeof WebGL2RenderingContext !== "undefined") {
      var G = WebGL2RenderingContext.prototype, curProgram = null;
      var shaderLen = function (_, a) { return lens.shader.get(a[0]) || 0; };
      var programLen = function (_, a) { return lens.program.get(a[0]) || 0; };
      var origSource = G.shaderSource, origAttach = G.attachShader, origUse = G.useProgram;
      G.shaderSource = function (shader, src) { lens.shader.set(shader, String(src).length); return origSource.apply(this, arguments); };
      G.attachShader = function (program, shader) { lens.program.set(program, (lens.program.get(program) || 0) + (lens.shader.get(shader) || 0)); return origAttach.apply(this, arguments); };
      G.useProgram = function (program) { curProgram = program; return origUse.apply(this, arguments); };
      wrapSync(G, "compileShader", "compile", shaderLen);
      wrapSync(G, "linkProgram", "compile", programLen);
      wrapSync(G, "getShaderParameter", "query", shaderLen);
      wrapSync(G, "getProgramParameter", "query", programLen);
      ["texImage2D", "texSubImage2D", "texImage3D", "texSubImage3D", "texStorage2D", "texStorage3D", "compressedTexImage2D", "generateMipmap", "bufferData"].forEach(function (n) { wrapSync(G, n, "upload"); });
      ["drawArrays", "drawElements", "drawArraysInstanced", "drawElementsInstanced", "drawRangeElements"].forEach(function (n) {
        var orig = G[n];
        if (typeof orig !== "function") return;
        G[n] = function () {
          if (curProgram === null || lens.drawn.has(curProgram)) return orig.apply(this, arguments);
          lens.drawn.add(curProgram);
          var t = performance.now();
          try { return orig.apply(this, arguments); }
          finally { suRec("draw1", n, performance.now() - t, lens.program.get(curProgram) || 0); }
        };
      });
    }
    if (typeof GPUDevice !== "undefined") {
      var D = GPUDevice.prototype;
      var codeLen = function (_, a) { return a[0] && a[0].code ? a[0].code.length : 0; };
      var origModule = D.createShaderModule;
      D.createShaderModule = function () {
        var t = performance.now(), m;
        try { m = origModule.apply(this, arguments); }
        finally { suRec("compile", "createShaderModule", performance.now() - t, codeLen(this, arguments)); }
        try { lens.module.set(m, codeLen(this, arguments)); } catch (e) { /* 字数を数えるだけ */ }
        return m;
      };
      wrapSync(D, "createRenderPipeline", "compile");
      wrapSync(D, "createComputePipeline", "compile");
      wrapAsync(D, "createRenderPipelineAsync", "compile");
      wrapAsync(D, "createComputePipelineAsync", "compile");
      if (typeof GPUShaderModule !== "undefined") wrapAsync(GPUShaderModule.prototype, "getCompilationInfo", null, function (self) { return lens.module.get(self) || 0; });
      if (typeof GPUAdapter !== "undefined") wrapAsync(GPUAdapter.prototype, "requestDevice", null);
      if (typeof GPUQueue !== "undefined") {
        wrapSync(GPUQueue.prototype, "writeTexture", "upload");
        wrapSync(GPUQueue.prototype, "copyExternalImageToTexture", "upload");
        wrapSync(GPUQueue.prototype, "submit", "submit");
      }
    }
  }
  var memory = null, growths = 0, wasmStart = null, wasmReady = null, initialBytes = null;
  if (typeof TeaVM !== "undefined" && TeaVM.wasmGC) {
    var loadModule = TeaVM.wasmGC.load;
    TeaVM.wasmGC.load = function (src, options) {
      if (options || wasmStart !== null) return loadModule.apply(this, arguments);
      wasmStart = performance.now();
      return loadModule.call(this, src, {
        installImports: function (imports) {
          memory = imports.env && imports.env.memory;
          initialBytes = memory ? memory.buffer.byteLength : null;
        },
        memory: { onResize: function () { growths++; } }
      }).then(function (module) { wasmReady = performance.now(); return module; });
    };
  }
  var endGl = null, frameId = 0, pendingFrame = null, latestGl = null;
  if (typeof fgeInitWebGl2 === "function") {
    var initGl = fgeInitWebGl2;
    fgeInitWebGl2 = function () {
      var value = initGl.apply(this, arguments);
      endGl = installGlMetrics(fgeGl);
      return value;
    };
  }
  function display() {
    var canvas = window.fgeCanvas;
    return [canvas ? canvas.width : null, canvas ? canvas.height : null, window.devicePixelRatio];
  }
  function memoryStats() {
    return { initialBytes: initialBytes, linearBytes: memory ? memory.buffer.byteLength : null, resizeNotifications: growths };
  }
  function distribution(values) {
    if (!values.length) return null;
    values.sort(function (a,b) { return a-b; });
    return { frames: values.length, median: q95(values, .5), p95: q95(values, .95), max: q95(values, 1) };
  }
  function finishFrame(ms) {
    var stop = performance.now(), id = ++frameId;
    latestGl = endGl ? endGl(id) : null;
    if (latestGl && window.fgeGlCacheStats) latestGl.skipped = window.fgeGlCacheStats();
    if (!measuring) return;
    var m = measuring, g = latestGl;
    m.cpu.push(ms);
    if (g && g.gpuFrame > m.start && g.gpuMs !== null) m.gpu.push(g.gpuMs);
    var size = display();
    if (size.join() !== m.size.join()) { m.size = size; m.resizes++; }
    pendingFrame = { id: id, stop: stop, cpu: ms, triangles: g && g.triangles,
      instances: g && g.instances, upload: g && g.uploadBytes, draws: g && g.draws };
    if (g) { m.triangles.push(g.triangles); m.instances.push(g.instances); }
  }
  function resumeFrame() {
    var f = pendingFrame, m = measuring;
    pendingFrame = null;
    if (!f || !m || f.id <= m.start) return;
    var wait = performance.now() - f.stop, total = f.cpu + wait;
    m.wait.push(wait);
    m.ticks.push(total);
    var row = [f.id, r1(total), r1(f.cpu), r1(wait), f.draws, f.triangles, f.instances, f.upload];
    m.recent.push(row);
    if (m.recent.length > 3) m.recent.shift();
    m.spikes.forEach(function (s) { if (f.id <= s.id + 2) s.rows.push(row); });
    if (total >= 50) {
      m.spikeCount++;
      m.spikes.push({ id: f.id, ms: r1(total), rows: m.recent.slice() });
      m.spikes.sort(function (a,b) { return b.ms-a.ms; });
      if (m.spikes.length > 5) m.spikes.pop();
    }
  }
  var sampleCpu = [], sampleWait = [];
  if (window.fgeStats && typeof fgeStats.lag === "function") {
    var origLag = fgeStats.lag;
    fgeStats.lag = function () {
      if (lastStop !== null) sampleWait.push(performance.now() - lastStop);
      lastStop = null;
      resumeFrame();
      return origLag.apply(this, arguments);
    };
  }
  var lastStop = null;
  if (window.fgeStats && typeof fgeStats.cpu === "function") {
    var origCpu = fgeStats.cpu;
    fgeStats.cpu = function (ms) {
      lastStop = performance.now();
      sampleCpu.push(ms);
      finishFrame(ms);
      var r = suRow(); r[SU_AT.cpu] = ms; r[1] = Math.round(performance.now());
      if (r[0] >= SU_FRAMES && !su.sent) sendStartup("frames");
      return origCpu.apply(this, arguments);
    };
  }
  try {
    new PerformanceObserver(function (l) {
      l.getEntries().forEach(function (e) {
        // 押す前（押した時刻より前に始まった task）と押した後で別の箱へ入れる。押す前の 400〜600 ms の塊が、押した後の上位 15 本を占めないように。
        var pre = !suTapped() || e.startTime < fgeBootTimes.tapAt, box = pre ? su.longTasksPreTap : su.longTasks;
        if (box.length < 200) box.push([Math.round(e.startTime), Math.round(e.duration)]);
      });
    }).observe({ type: "longtask", buffered: true });
  } catch (e) { /* longtask を持たないブラウザ */ }
  var r1 = function (x) { return Math.round(x * 10) / 10; };
  function sendStartup(why) {
    var rows = su.rows.map(function (r) { return r.map(function (v, i) { return i === 0 || i === 1 || i >= 9 ? v : r1(v); }); });
    var totals = {}, over100 = 0, cpuMax = 0, cpuMaxF = 0;
    SU_COLS.slice(2, 9).forEach(function (c, k) { totals[c] = r1(rows.reduce(function (a, r) { return a + r[2 + k]; }, 0)); });
    rows.forEach(function (r) { if (r[0] > 0 && r[2] > 100) over100++; if (r[2] > cpuMax) { cpuMax = r[2]; cpuMaxF = r[0]; } });
    var cats = {};
    Object.keys(su.cats).forEach(function (n) { var c = su.cats[n]; cats[n] = { n: c.n, ms: r1(c.ms), max: r1(c.max), preTapN: c.preTapN, preTapMs: r1(c.preTapMs) }; });
    var bt = typeof fgeBootTimes !== "undefined" ? fgeBootTimes : {};
    var at = function (v) { return typeof v === "number" && v >= 0 ? Math.round(v) : null; };
    var worst = function (list) { return list.slice().sort(function (a, b) { return b[1] - a[1]; }).slice(0, 15).sort(function (a, b) { return a[0] - b[0]; }); };
    var busy = su.longTasksPreTap.reduce(function (a, t) { return a + t[1]; }, 0);
    var tapped = bt.atTap ? Object.assign({}, bt.atTap, { preTapBusyMs: busy }) : null;
    var m = { why: why, backend: backendName(), frames: su.rows.length ? su.rows[su.rows.length - 1][0] : 0,
      memory: memoryStats(), origin: { openAt: 0, wasmStartAt: at(wasmStart), wasmReadyAt: at(wasmReady), readyAt: at(bt.readyAt), mainAt: at(bt.mainAt), gateAt: at(bt.gateAt), tapAt: at(bt.tapAt), firstFrameAt: at(bt.firstFrameAt), firstPresentAt: at(bt.firstPresentAt), nowAt: Math.round(performance.now()),
        gateWaitMs: bt.gateAt >= 0 && bt.tapAt > bt.gateAt ? Math.round(bt.tapAt - bt.gateAt) : 0 },
      atTap: tapped, glbFellBack: typeof fgeGlbBootFellBackCount === "function" ? fgeGlbBootFellBackCount() : 0,
      totals: totals, over100: over100, cpuMax: cpuMax, cpuMaxFrame: cpuMaxF, cats: cats,
      top: su.top.map(function (e) { return { name: e.name, ms: r1(e.ms), f: e.f, at: e.at, len: e.len }; }), longTasksPreTap: worst(su.longTasksPreTap), longTasks: worst(su.longTasks), cols: SU_COLS, rows: rows };
    if (bytesOf(JSON.stringify(m)) > SU_BYTES) {
      // 1 行 32 KB の上限の内へ: 何も起きなかったコマの行を落とす（合計と名前ごとの数は残る）。
      m.rows = rows.filter(function (r) { return r[0] === 0 || r[2] > 20 || r[3] + r[4] + r[5] + r[6] + r[7] + r[8] > 0.5; });
      m.rowsThinned = true;
    }
    if (why === "frames") su.sent = true;
    push("startup", m); flush(false);
  }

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
      if (it.onReply) {
        it.onReply(String(text));
      } else if (it.id !== null) {
        var r = { id: it.id, op: "rd", ok: true, text: String(text) };
        if (resumedWhy) { r.resumed = resumedWhy; resumedWhy = null; }
        sendResult(r);
      }
      if (it.done) it.done();
    },
    due: function () { var n = performance.now(); if (n - lastDue < 1000) return false; lastDue = n; return true; },
    frame: function (json) { try { wasmFrame = JSON.parse(json); } catch (e) { note("telemetry frame: " + e); } }
  };

  // 親エディタの iframe 内では postMessage 経由の直接 rd 命令も 1 コマで処理する（web-serve と共存・同一 origin & parent のみ許可）
  if (window.parent !== window) {
    window.addEventListener("message", function (ev) {
      if (ev.source !== window.parent) return;
      if (ev.origin !== window.location.origin) return;
      var d = ev.data;
      if (!d || d.type !== "fge:demo-rd") return;
      var raw = String(d.raw || "");
      if (!validRd(raw)) return;
      var pmId = d.id;
      var replyOrigin = ev.origin;
      var it = {
        id: null,
        raw: raw,
        timer: 0,
        onReply: function (text) {
          try { window.parent.postMessage({ type: "fge:demo-rd-reply", id: pmId, text: text }, replyOrigin); } catch (e) {}
        }
      };
      it.timer = setTimeout(function () {
        var at = reqs.indexOf(it);
        if (at >= 0) reqs.splice(at, 1);
        if (current === it) current = null;
      }, RD_TIMEOUT_MS);
      enqueue(it);
    });
  }

  // ── 機械 → 頁 ──
  // 命令: { id, op: "rd", raw, hold? }  RemoteDebug の要求の字（"GET /state"・"POST /step\n<flow>"・"POST /start?name=…"・"POST /flow\n…"・"POST /resume"）
  //       { id, op: "keys", steps: [{ s: 秒, code?: KeyboardEvent.code }], loop?, measure?: 秒 }  キーの台本を流し、measure 秒のあいだ測る
  //       { id, op: "measure", seconds, diagnostics?: false }  測るだけ（false なら測る間だけ描き手の診断を切る）
  //       { id, op: "startup" }  起動の内訳（k:"startup"）を今の分で 1 度送る（300 コマに届く前でも）
  //       { id, op: "reload", query }  頁を query（telemetry の鍵は持ち回す）で開き直す = 始まりの場面・引数・backend を替える
  var measuring = null, stopKeys = null, holdTimer = 0, polls = 0, pollFails = 0, seen = Object.create(null);
  var q95 = function (a, p) { return a.length ? +a[Math.min(a.length - 1, Math.floor(p * a.length))].toFixed(2) : null; };
  var measureFor = function (sec, diagnostics, done) {
    var begin = function () {
      measuring = { gaps: [], cpu: [], wait: [], ticks: [], gpu: [], triangles: [], instances: [],
        recent: [], spikes: [], spikeCount: 0, start: frameId, size: display(), resizes: 0,
        t0: performance.now(), hiddenSeen: document.hidden };
      setTimeout(function () {
        var m = measuring, el = (performance.now() - m.t0) / 1000;
        var gaps = m.gaps.sort(function (a, b) { return a - b; }), cpu = m.cpu;
        cpu.sort(function (a, b) { return a - b; });
        var over = function (x) { return gaps.filter(function (v) { return v > x; }).length; };
        var sum = cpu.reduce(function (a, b) { return a + b; }, 0);
        var r = { seconds: +el.toFixed(1), fps: +(gaps.length / el).toFixed(1),
          frames: gaps.length, intervalMedian: q95(gaps, 0.5), intervalP95: q95(gaps, 0.95), intervalP99: q95(gaps, 0.99),
          intervalMax: gaps.length ? +gaps[gaps.length - 1].toFixed(2) : null, over10ms: over(10), over16ms: over(17.5),
          cpuFrames: cpu.length, cpuMedian: q95(cpu, 0.5), cpuP95: q95(cpu, 0.95), cpuP99: q95(cpu, 0.99), cpuMean: cpu.length ? +(sum / cpu.length).toFixed(2) : null,
          gameFps: r1(cpu.length / el), waitMs: distribution(m.wait), tickMs: distribution(m.ticks),
          gpuMs: distribution(m.gpu), triangles: distribution(m.triangles), instances: distribution(m.instances),
          canvas: m.size, resizes: m.resizes, memory: memoryStats(), gl: latestGl,
          spikeCount: m.spikeCount, spikes: m.spikes,
          spikeCols: ["id","tickMs","cpuMs","waitMs","draws","triangles","instances","bufferBytes"],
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
    if (cmd.op === "startup") { sendStartup("cmd"); sendResult({ id: cmd.id, op: "startup", ok: true }); return Promise.resolve(); }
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
  var frames = 0, since = performance.now(), last = since, worst = 0;
  var tick = function (now) {
    if (measuring && last >= measuring.t0) measuring.gaps.push(now - last);
    frames++; worst = Math.max(worst, now - last); last = now;
    if (now - since >= 2000) {
      var lag = fgeStats.lagRing.summary();
      var sample = { fps: +(frames * 1000 / (now - since)).toFixed(1), worstGapMs: +worst.toFixed(1), backend: backendName(),
        cpu: distribution(sampleCpu), waitMs: distribution(sampleWait), gameFps: r1(sampleCpu.length * 1000 / (now-since)),
        canvas: display(), memory: memoryStats(), gl: latestGl,
        lag: lag.frames ? lag.median : null, hidden: document.hidden };
      if (wasmFrame !== null) sample.wasm = wasmFrame;
      if (resumedWhy === "disconnected") { sample.resumed = resumedWhy; resumedWhy = null; }
      if (errors.length > 0) { sample.errors = errors; errors = []; }
      push("sample", sample);
      sampleCpu = []; sampleWait = []; frames = 0; worst = 0; since = now;
    }
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
  document.addEventListener("visibilitychange", function () { if (measuring && document.hidden) measuring.hiddenSeen = true; if (document.hidden) { push("hidden", {}); flush(true); } });
  setInterval(function () { flush(false); }, 3000);
  addEventListener("pagehide", function () { if (!su.sent && su.rows.length > 0) sendStartup("leave"); push("bye", {}); flush(true); });
  // hello を送って受け手に頁（sid）を知らせてから、命令の長い待ちを始める（sid を省いた命令は最後に hello した頁へ渡る）。
  flush(false).then(function () { polls++; pollLoop(); });
})();

// IDs represent draw targets, not semantic passes. A renderer can reuse one target.
function installGlMetrics(gl) {
  const ids = new WeakMap();
  const ext = gl.getExtension("EXT_disjoint_timer_query_webgl2");
  const pending = [];
  let target = 0, next = 1, current = null, active = null;
  let draws = 0, triangles = 0, instances = 0, uploadBytes = 0, passes = [];
  function wrap(name, observe) {
    const original = gl[name];
    if (!original) return;
    gl[name] = function () {
      observe.apply(null, arguments);
      return original.apply(this, arguments);
    };
  }
  wrap("bindFramebuffer", (binding, fb) => {
    if (binding === gl.READ_FRAMEBUFFER) return;
    if (fb && !ids.has(fb)) ids.set(fb, next++);
    target = fb ? ids.get(fb) : 0;
  });
  function draw(mode, count, n = 1) {
    if (!draws && ext && pending.length < 8 && !gl.isContextLost()) {
      active = gl.createQuery();
      if (active) gl.beginQuery(ext.TIME_ELAPSED_EXT, active);
    }
    if (!current || current[0] !== target) {
      current = passes.length < 12 ? [target, 0, 0, 0] : passes[12] || [-1, 0, 0, 0];
      if (passes.length < 13) passes.push(current);
    }
    const total = n * (mode === gl.TRIANGLES ? Math.floor(count / 3) :
      mode === gl.TRIANGLE_STRIP || mode === gl.TRIANGLE_FAN ? Math.max(0, count - 2) : 0);
    draws++;
    triangles += total;
    instances += n;
    current[1]++;
    current[2] += total;
    current[3] += n;
  }
  wrap("drawArrays", (mode, first, count) => draw(mode, count));
  wrap("drawElements", (mode, count) => draw(mode, count));
  wrap("drawRangeElements", (mode, start, end, count) => draw(mode, count));
  wrap("drawArraysInstanced", (mode, first, count, n) => draw(mode, count, n));
  wrap("drawElementsInstanced", (mode, count, type, offset, n) => draw(mode, count, n));
  function upload(data, offset, length) {
    if (!data || !data.byteLength) return;
    const size = data.BYTES_PER_ELEMENT || 1;
    uploadBytes += length ? length * size : data.byteLength - (offset || 0) * size;
  }
  wrap("bufferData", (binding, data, usage, offset, length) => upload(data, offset, length));
  wrap("bufferSubData", (binding, dest, data, offset, length) => upload(data, offset, length));
  const bound = new Map(), sizes = new WeakMap(), textures = new Map(), levels = new WeakMap();
  let bufferBytes = 0, textureBytes = 0, textureUploadBytes = 0, unit = gl.TEXTURE0;
  let viewport = [0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight];
  wrap("viewport", (x, y, w, h) => { viewport = [x, y, w, h]; });
  wrap("bindBuffer", (target, buffer) => bound.set(target, buffer));
  function resizeBuffer(buffer, bytes) {
    if (!buffer) return;
    bufferBytes += bytes - (sizes.get(buffer) || 0);
    sizes.set(buffer, bytes);
  }
  wrap("deleteBuffer", buffer => resizeBuffer(buffer, 0));
  wrap("bufferData", (target, data, usage, offset, length) => {
    const size = data && data.BYTES_PER_ELEMENT || 1;
    resizeBuffer(bound.get(target), typeof data === "number" ? data :
      length ? length * size : (data && data.byteLength || 0) - (offset || 0) * size);
  });
  wrap("activeTexture", value => { unit = value; });
  wrap("bindTexture", (target, tex) => { if (target === gl.TEXTURE_2D) textures.set(unit, tex); });
  function bpp(format) {
    if ([gl.R8, gl.RED, gl.ALPHA].includes(format)) return 1;
    if ([gl.RG8, gl.RG, gl.R16F, gl.DEPTH_COMPONENT16, gl.RGB565, gl.RGBA4].includes(format)) return 2;
    if ([gl.RGB, gl.RGB8, gl.SRGB8].includes(format)) return 3;
    if ([gl.RGBA16F, gl.RG32F, gl.DEPTH32F_STENCIL8].includes(format)) return 8;
    if (format === gl.RGBA32F) return 16;
    return 4;
  }
  function allocate(level, w, h, bytes) {
    const tex = textures.get(unit);
    if (!tex || !(w > 0 && h > 0)) return;
    if (!levels.has(tex)) levels.set(tex, new Map());
    const m = levels.get(tex);
    textureBytes += w * h * bytes - (m.get(level)?.size || 0);
    m.set(level, { w, h, bytes, size: w * h * bytes });
  }
  wrap("deleteTexture", tex => {
    if (!levels.has(tex)) return;
    for (const entry of levels.get(tex).values()) textureBytes -= entry.size;
    levels.delete(tex);
  });
  function mipmaps(w, h, bytes, count) {
    for (let i = 1; i < count && (w > 1 || h > 1); i++) {
      w = Math.max(1, w >> 1);
      h = Math.max(1, h >> 1);
      allocate(i, w, h, bytes);
    }
  }
  wrap("generateMipmap", target => {
    const base = levels.get(textures.get(unit))?.get(0);
    if (target === gl.TEXTURE_2D && base) mipmaps(base.w, base.h, base.bytes, 32);
  });
  wrap("texStorage2D", (target, count, format, w, h) => {
    if (target !== gl.TEXTURE_2D) return;
    allocate(0, w, h, bpp(format));
    mipmaps(w, h, bpp(format), count);
  });
  function transfer(sub, args) {
    if (args[0] !== gl.TEXTURE_2D) return;
    const small = args.length < 9, src = small ? args[args.length - 1] : args[8];
    const w = small ? src?.width : args[sub ? 4 : 3], h = small ? src?.height : args[sub ? 5 : 4];
    if (!(w > 0 && h > 0)) return;
    if (!sub) allocate(args[1], w, h, bpp(args[2]));
    if (src != null) {
      const type = small ? args[args.length - 2] : args[7];
      textureUploadBytes += w * h * bpp(small ? args[args.length - 3] : args[6]) *
        (type === gl.FLOAT ? 4 : type === gl.HALF_FLOAT ? 2 : 1);
    }
  }
  wrap("texImage2D", function () { transfer(false, arguments); });
  wrap("texSubImage2D", function () { transfer(true, arguments); });
  return function(frameId) {
    let gpuMs = null, gpuFrame = null;
    if (active) {
      gl.endQuery(ext.TIME_ELAPSED_EXT);
      pending.push({ query: active, frameId });
      active = null;
    }
    // Avoid synchronizing with work just submitted. Drop all samples on a clock reset.
    if (pending.length && (gl.isContextLost() || gl.getParameter(ext.GPU_DISJOINT_EXT))) {
      for (const item of pending) gl.deleteQuery(item.query);
      pending.length = 0;
    } else if (pending.length && pending[0].frameId !== frameId &&
               gl.getQueryParameter(pending[0].query, gl.QUERY_RESULT_AVAILABLE)) {
      const item = pending.shift();
      gpuFrame = item.frameId;
      gpuMs = Math.round(gl.getQueryParameter(item.query, gl.QUERY_RESULT) / 1000) / 1000;
      gl.deleteQuery(item.query);
    }
    const sample = { draws, triangles, instances, passes, gpuMs, gpuFrame, uploadBytes, textureUploadBytes, bufferBytes, textureBytes, viewport };
    textureUploadBytes = 0;
    current = null;
    draws = triangles = instances = uploadBytes = 0;
    passes = [];
    return sample;
  };
}
