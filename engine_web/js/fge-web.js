// fge-web.js — ブラウザ版の頁の中身。素材を取ってきて表にし、「押して始める」で音を起こしてから wasm の main を呼ぶ。
// wasm（fge.web の Java）は下の fge* の名前だけを呼ぶ。GL の物・音・キーの表はここに置き、wasm には int と字と数だけを渡す。
// 束の形（bundle.json）は書き出しの道具（bin/fge export-web）が決める。
"use strict";

// ── GL の物の表（0 は null）──
// WhyNot: 消した id を使い回さない — 古い id のまま別の種類の物（テクスチャの所にバッファ）が渡り、WebGL が TypeError で落ちる。
//   デスクトップの GL は種類ごとに名前が分かれているのでそうならない。
var fgeGl = null;
var fgeH = [null];
function fgeNew(obj) { fgeH.push(obj); return fgeH.length - 1; }
function fgeFree(id) { if (id > 0) fgeH[id] = null; }

var fgeU = [];
var fgeUByProgram = new Map();
function fgeUniformLocation(program, name) {
  var names = fgeUByProgram.get(program);
  if (names === undefined) { names = new Map(); fgeUByProgram.set(program, names); }
  var known = names.get(name);
  if (known !== undefined) return known;
  var loc = fgeGl.getUniformLocation(fgeH[program], name);
  var id = -1;
  if (loc !== null) { id = fgeU.length; fgeU.push(loc); }
  names.set(name, id);
  return id;
}
function fgeDeleteProgram(program) {
  fgeGl.deleteProgram(fgeH[program]);
  fgeFree(program);
  var names = fgeUByProgram.get(program);
  if (names !== undefined) { names.forEach(function (id) { if (id >= 0) fgeU[id] = null; }); fgeUByProgram.delete(program); }
}

// URL のクエリの鍵と値を並び順に [鍵1, 値1, 鍵2, 値2, …]（デコード済み）。WebLayer.devTools が始まりの名前と引数にする。
// WhyNot: 頁が自分で読む鍵（input・size…）をここで外さない — 外す一覧は App.DevTools.pageQueryKeys の 1 か所。
function fgeQueryPairs() {
  var out = [];
  new URLSearchParams(location.search).forEach(function (value, key) { out.push(key, value); });
  return out;
}

// 頁の旗（?fge= と道具が入れる window.fgeDev。読み手は書き出しが index.html の頭に埋める fge-switches.js・docs/web-export.md の「頁の旗」）。
// WhyNot: 読み手が無い頁で止めない — 書き出しを通さずに置いた頁でも、旗の効かない普段の起動として遊べる。
var fgeSwitches = (function () {
  if (typeof fgePageSwitches !== "function") {
    console.error("[fge] 頁の旗の読み手（fge-switches.js）が index.html に無い — 旗は効かない（bin/fge export-web で書き出し直す）");
    return { fps: false, backend: "", net: "", sw: true, input: "", orientation: "", size: "", glcheck: false, loadtime: false,
             capture: 0, deferred: "", usedAssets: false, webgpuFail: "", errors: false, noworker: false, preloadahead: false, tapfirst: false, autostart: false, shadowCacheOff: false, telemetry: "" };
  }
  var read = fgePageSwitches();
  read.legacy.forEach(function (l) { console.warn("[fge] ?" + l.from + " は ?fge=" + l.to + " に替わった（次の版で読まなくなる）"); });
  if (read.unknown.length > 0) console.warn("[fge] ?fge= の知らない語を捨てた: " + read.unknown.join(","));
  return read.switches;
})();

// ?fge=errors: console の誤りと知らせ・止まった理由・GPU の名前と上限を画面の下に重ねる（コンソールを開けないスマホで確かめる時）。
// WhyNot: console.log を全部は重ねない — [loadtime] などの毎回の行で誤りが流れて読めなくなる。描き手の行と、誤りの語を含む行（シェーダーの組み立ての失敗は println で出る）だけ拾う。
// WhyNot: 上限は描き手の文脈から読まない — 描き手の準備で落ちた時ほど要る数で、別の canvas と adapter から読めば準備の成否に左右されない。
var fgeErrorLines = [];
function fgeWireErrorOverlay() {
  if (!fgeSwitches.errors) return;
  var el = null;
  var show = function () {
    if (el === null) {
      if (!document.body) return;
      el = document.createElement("pre");
      // WhyNot: 欄で指を受けない — スマホでは十字ボタンと決定の上に重なり、遊んで確かめられなくなる。読むのはスクリーンショットで足りるので、新しい行を上に置く。
      el.style.cssText = "position:fixed;left:0;right:0;bottom:0;max-height:45vh;overflow:hidden;margin:0;z-index:10000;padding:6px 8px;" +
        "font:11px/1.35 monospace;color:#fff;background:rgba(0,0,0,.72);white-space:pre-wrap;word-break:break-all;pointer-events:none";
      document.body.appendChild(el);
    }
    var gpu = fgeErrorLines.filter(function (l) { return l.indexOf("[gpu]") >= 0; });
    var rest = fgeErrorLines.filter(function (l) { return l.indexOf("[gpu]") < 0; }).reverse();
    el.textContent = gpu.concat(rest).join("\n");
  };
  var add = function (kind, args) {
    var text = Array.prototype.map.call(args, function (a) { return a && a.stack ? a.stack : String(a); }).join(" ");
    fgeErrorLines.push(kind + " " + text);
    if (fgeErrorLines.length > 200) fgeErrorLines.shift();
    show();
  };
  ["error", "warn", "log"].forEach(function (k) {
    var orig = console[k].bind(console);
    console[k] = function () {
      orig.apply(null, arguments);
      var first = String(arguments[0]);
      if (k !== "log" || /^\[(webgpu|backend|gpu)\]|error|fail|bug|shader|誤り|失敗|落ち|読めない|止ま/i.test(first)) add(k === "log" ? "i" : k === "warn" ? "W" : "E", arguments);
    };
  });
  window.addEventListener("error", function (e) { add("E", [e.message + " @" + e.filename + ":" + e.lineno]); });
  window.addEventListener("unhandledrejection", function (e) { add("E", [e.reason && e.reason.stack || e.reason]); });
  try {
    var gl = document.createElement("canvas").getContext("webgl2");
    if (gl) {
      var dbg = gl.getExtension("WEBGL_debug_renderer_info");
      var p = function (n) { return n + "=" + gl.getParameter(gl[n]); };
      add("i", ["[gpu] webgl2 " + (dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER)),
        p("MAX_TEXTURE_IMAGE_UNITS"), p("MAX_VERTEX_TEXTURE_IMAGE_UNITS"), p("MAX_COMBINED_TEXTURE_IMAGE_UNITS"),
        p("MAX_VERTEX_UNIFORM_VECTORS"), p("MAX_FRAGMENT_UNIFORM_VECTORS"), p("MAX_UNIFORM_BLOCK_SIZE"),
        p("MAX_TEXTURE_SIZE"), p("MAX_ARRAY_TEXTURE_LAYERS"), p("MAX_VERTEX_ATTRIBS"), p("MAX_VARYING_VECTORS"),
        "float_rt=" + !!gl.getExtension("EXT_color_buffer_float")]);
    } else add("W", ["[gpu] webgl2 の文脈を取れない"]);
  } catch (err) { add("W", ["[gpu] webgl2 の上限を読めない: " + err]); }
  if (navigator.gpu) {
    navigator.gpu.requestAdapter().then(function (a) {
      if (!a) { add("W", ["[gpu] webgpu の adapter を取れない"]); return; }
      var i = a.info || {};
      var keys = ["maxStorageBuffersPerShaderStage", "maxStorageBuffersInVertexStage", "maxStorageBuffersInFragmentStage",
        "maxSampledTexturesPerShaderStage", "maxSamplersPerShaderStage", "maxUniformBuffersPerShaderStage", "maxBindGroups",
        "maxStorageBufferBindingSize", "maxUniformBufferBindingSize", "maxTextureDimension2D", "maxTextureArrayLayers",
        "maxVertexBuffers", "maxVertexAttributes", "maxInterStageShaderVariables", "maxColorAttachmentBytesPerSample"];
      add("i", ["[gpu] webgpu " + [i.vendor, i.architecture, i.device, i.description].filter(Boolean).join(" ")]
        .concat(keys.filter(function (k) { return typeof a.limits[k] === "number"; }).map(function (k) { return k + "=" + a.limits[k]; }))
        .concat(["core=" + a.features.has("core-features-and-limits")]));
    }, function (err) { add("W", ["[gpu] webgpu の adapter で誤り: " + err]); });
  } else add("i", ["[gpu] navigator.gpu が無い"]);
  if (!document.body) document.addEventListener("DOMContentLoaded", show);
}
fgeWireErrorOverlay();

// WhyNot: 普段の起動で見ない — getError は GPU の待ちになり、1 コマが何倍にも延びる。
var fgeGlCheck = { calls: 0, errors: 0, seen: Object.create(null), counts: Object.create(null) };
var fgeGlCacheStats = null;
// WebGL の状態は context ごと。診断用の glcheck では省略せず全呼び出しを検査する。
function fgeCacheGlState(gl) {
  var program = null, unit = gl.TEXTURE0, textures = [], caps = Object.create(null);
  var values = new WeakMap(), stateHits = 0, uniformHits = 0;
  var use = gl.useProgram, active = gl.activeTexture, bind = gl.bindTexture, remove = gl.deleteTexture;
  gl.useProgram = function (p) {
    if (program === p) { stateHits++; return; }
    use.call(gl, p);
    program = p;
  };
  gl.activeTexture = function (u) {
    if (unit === u) { stateHits++; return; }
    active.call(gl, u);
    unit = u;
  };
  gl.bindTexture = function (target, texture) {
    if (target === gl.TEXTURE_2D) {
      var slot = unit - gl.TEXTURE0;
      if (textures[slot] === texture) { stateHits++; return; }
      textures[slot] = texture;
    }
    bind.call(gl, target, texture);
  };
  gl.deleteTexture = function (texture) {
    for (var i = 0; i < textures.length; i++) if (textures[i] === texture) textures[i] = undefined;
    remove.call(gl, texture);
  };
  ["enable", "disable"].forEach(function (key) {
    var original = gl[key], on = key === "enable";
    gl[key] = function (cap) {
      if (caps[cap] === on) { stateHits++; return; }
      original.call(gl, cap);
      caps[cap] = on;
    };
  });
  // 配列は別の location から一括上書きできる。個別の要素を記憶しない。
  var lookup = gl.getUniformLocation, link = gl.linkProgram;
  var tables = new WeakMap();
  gl.getUniformLocation = function (p, name) {
    var loc = lookup.call(gl, p, name);
    if (!loc) return loc;
    var table = tables.get(p);
    if (!table) { table = Object.create(null); tables.set(p, table); }
    var base = name.split("[", 1)[0];
    if (name === base && !table[base]) {
      var entry = { program:p, key:null };
      table[base] = entry;
      values.set(loc, entry);
    } else {
      if (table[base]) table[base].program = undefined;
      table[base] = { program:undefined };
    }
    return loc;
  };
  gl.linkProgram = function (p) {
    var table = tables.get(p);
    if (table) {
      Object.keys(table).forEach(function (name) { table[name].program = undefined; });
      tables.delete(p);
    }
    link.call(gl, p);
  };
  ["uniform1fv","uniform2fv","uniform3fv","uniform4fv","uniform1iv"].forEach(function (key) {
    var original = gl[key];
    if (!original) return;
    gl[key] = function (loc) {
      var entry = values.get(loc);
      if (entry) entry.key = null;
      return original.apply(gl, arguments);
    };
  });
  ["uniform1i","uniform1f","uniform2f","uniform3f","uniform4f"].forEach(function (key) {
    var original = gl[key];
    gl[key] = function (loc,a,b,c,d) {
      var entry = values.get(loc);
      if (entry && entry.program === program) {
        if (entry.key === key && Object.is(entry.a,a) && Object.is(entry.b,b) &&
            Object.is(entry.c,c) && Object.is(entry.d,d)) { uniformHits++; return; }
        entry.key = key; entry.a = a; entry.b = b; entry.c = c; entry.d = d;
      }
      original.apply(gl, arguments);
    };
  });
  return function () {
    var counts = { state:stateHits, uniforms:uniformHits };
    stateHits = uniformHits = 0;
    return counts;
  };
}

function fgeCheckedGl(gl) {
  if (!fgeSwitches.glcheck) return gl;
  var wrapped = Object.create(null);
  return new Proxy(gl, {
    get: function (target, name) {
      var v = target[name];
      if (typeof v !== "function") return v;
      if (wrapped[name]) return wrapped[name];
      wrapped[name] = function () {
        var result = v.apply(target, arguments);
        fgeGlCheck.calls++;
        fgeGlCheck.counts[name] = (fgeGlCheck.counts[name] || 0) + 1;
        var code = target.getError();
        if (code !== target.NO_ERROR) {
          fgeGlCheck.errors++;
          var key = String(name) + ":" + code;
          if (!fgeGlCheck.seen[key]) { fgeGlCheck.seen[key] = true; console.error("[glcheck] " + String(name) + " の後に GL の誤り 0x" + code.toString(16)); }
        }
        return result;
      };
      return wrapped[name];
    }
  });
}

function fgeEsSource(src) {
  var head = "#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2D;\nprecision highp sampler2DArray;\n";
  var m = /^\s*#version[^\n]*\n/.exec(src);
  return m ? head + src.slice(m[0].length) : head + src;
}

var fgeArgbScratch = new Uint8Array(0);
function fgeArgbBytes(n) {
  if (fgeArgbScratch.length < n * 4) fgeArgbScratch = new Uint8Array(n * 4);
  return fgeArgbScratch;
}
function fgeTexImageArgbLevel(level, w, h, argb, from) {
  var n = w * h;
  var out = fgeArgbBytes(n);
  for (var i = 0; i < n; i++) {
    var p = argb[from + i];
    var o = i * 4;
    out[o] = (p >>> 16) & 255;
    out[o + 1] = (p >>> 8) & 255;
    out[o + 2] = p & 255;
    out[o + 3] = (p >>> 24) & 255;
  }
  fgeGl.texImage2D(fgeGl.TEXTURE_2D, level, fgeGl.RGBA8, w, h, 0, fgeGl.RGBA, fgeGl.UNSIGNED_BYTE, out.subarray(0, n * 4));
}

var fgeDecodeTimes = fgeSwitches.loadtime ? { count: 0, ms: 0 } : null;

var fgeReadFramebuffer = null;
function fgeReadTextureArgb(texture, w, h, argb) {
  if (!fgeReadGlTextureArgb(fgeH[texture], w, h, argb)) console.warn("[fge] テクスチャ " + texture + " を読み戻せない（FBO が不完全）— 透明な黒で続ける");
}
// gl を省くと canvas の文脈（fgeGl）。読み戻しの FBO は文脈ごとに持つ（別の文脈の物は使えない）。
function fgeReadGlTextureArgb(texture, w, h, argb, gl) {
  gl = gl || fgeGl;
  var readFramebuffer;
  if (gl === fgeGl) {
    if (fgeReadFramebuffer === null) fgeReadFramebuffer = gl.createFramebuffer();
    readFramebuffer = fgeReadFramebuffer;
  } else {
    if (fgeDecodeReadFramebuffer === null) fgeDecodeReadFramebuffer = gl.createFramebuffer();
    readFramebuffer = fgeDecodeReadFramebuffer;
  }
  var n = w * h;
  var bytes = fgeArgbBytes(n).subarray(0, n * 4);
  // WhyNot: FRAMEBUFFER へ付けない — 描画の途中で呼ばれるので、描き先まで替わる。読む側の READ_FRAMEBUFFER だけを替えて戻す。
  var before = gl.getParameter(gl.READ_FRAMEBUFFER_BINDING);
  gl.bindFramebuffer(gl.READ_FRAMEBUFFER, readFramebuffer);
  gl.framebufferTexture2D(gl.READ_FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
  // WhyNot: 確かめずに読まない — 不完全な FBO の readPixels は誤りだけを残し、使い回す置き場の前の絵が成功として返る。
  var complete = gl.checkFramebufferStatus(gl.READ_FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE;
  if (complete) gl.readPixels(0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, bytes);
  gl.framebufferTexture2D(gl.READ_FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, null, 0);
  gl.bindFramebuffer(gl.READ_FRAMEBUFFER, before);
  if (!complete) return false;
  for (var i = 0; i < n; i++) {
    var o = i * 4;
    argb[i] = (bytes[o + 3] << 24) | (bytes[o] << 16) | (bytes[o + 1] << 8) | bytes[o + 2];
  }
  return true;
}

var fgeCopyFramebuffer = null;
// WhyNot: copyTexImage2D で写さない — 透けない絵は RGB8 で上げていて、RGB8 の FBO から RGBA8 へは写せない（ES 3.0 の決まり）。blit は形式を替えて写せる。
// WhyNot: 鋏（SCISSOR_TEST）を付けたまま blit しない — blit も鋏で切られ、描きかけの場面の鋏の外が写らない。
// WhyNot: colorMask を外さない — blit に効く断片の操作は画素の持ち主の検査と鋏だけ（ES 3.0 の決まり）。
function fgeCopyTextureLevel0(source, w, h) {
  var dest = fgeGl.getParameter(fgeGl.TEXTURE_BINDING_2D);
  fgeGl.texImage2D(fgeGl.TEXTURE_2D, 0, fgeGl.RGBA8, w, h, 0, fgeGl.RGBA, fgeGl.UNSIGNED_BYTE, null);
  if (fgeReadFramebuffer === null) fgeReadFramebuffer = fgeGl.createFramebuffer();
  if (fgeCopyFramebuffer === null) fgeCopyFramebuffer = fgeGl.createFramebuffer();
  var beforeRead = fgeGl.getParameter(fgeGl.READ_FRAMEBUFFER_BINDING);
  var beforeDraw = fgeGl.getParameter(fgeGl.DRAW_FRAMEBUFFER_BINDING);
  var scissor = fgeGl.isEnabled(fgeGl.SCISSOR_TEST);
  fgeGl.bindFramebuffer(fgeGl.READ_FRAMEBUFFER, fgeReadFramebuffer);
  fgeGl.framebufferTexture2D(fgeGl.READ_FRAMEBUFFER, fgeGl.COLOR_ATTACHMENT0, fgeGl.TEXTURE_2D, fgeH[source], 0);
  fgeGl.bindFramebuffer(fgeGl.DRAW_FRAMEBUFFER, fgeCopyFramebuffer);
  fgeGl.framebufferTexture2D(fgeGl.DRAW_FRAMEBUFFER, fgeGl.COLOR_ATTACHMENT0, fgeGl.TEXTURE_2D, dest, 0);
  var complete = fgeGl.checkFramebufferStatus(fgeGl.READ_FRAMEBUFFER) === fgeGl.FRAMEBUFFER_COMPLETE &&
    fgeGl.checkFramebufferStatus(fgeGl.DRAW_FRAMEBUFFER) === fgeGl.FRAMEBUFFER_COMPLETE;
  var copied = false;
  if (complete) {
    if (scissor) fgeGl.disable(fgeGl.SCISSOR_TEST);
    // WhyNot: 前に溜まった誤りを残さない — blit の誤りと見分けられず、写せたのに読み戻しへ落ちる。
    fgeGl.getError();
    fgeGl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, fgeGl.COLOR_BUFFER_BIT, fgeGl.NEAREST);
    copied = fgeGl.getError() === fgeGl.NO_ERROR;
    if (scissor) fgeGl.enable(fgeGl.SCISSOR_TEST);
  }
  fgeGl.framebufferTexture2D(fgeGl.DRAW_FRAMEBUFFER, fgeGl.COLOR_ATTACHMENT0, fgeGl.TEXTURE_2D, null, 0);
  fgeGl.framebufferTexture2D(fgeGl.READ_FRAMEBUFFER, fgeGl.COLOR_ATTACHMENT0, fgeGl.TEXTURE_2D, null, 0);
  fgeGl.bindFramebuffer(fgeGl.DRAW_FRAMEBUFFER, beforeDraw);
  fgeGl.bindFramebuffer(fgeGl.READ_FRAMEBUFFER, beforeRead);
  if (!copied) console.warn("[fge] テクスチャ " + source + " を GPU の中で写せない（" + (complete ? "blit の誤り" : "FBO が不完全") + "）— 読み戻して写す");
  return copied;
}

function fgeDecodeFailed(why) { return { error: "絵を解けない: " + why, width: 0, height: 0, argb: null }; }
// 絵を解く WebGL2 の文脈。canvas の文脈（fgeGl）が無い時（WebGPU で描く頁）は、隠した OffscreenCanvas の webgl2 を初めて要った時に作る。
// WhyNot: WebGPU で ImageBitmap を ARGB へ解かない — 読み戻しの mapAsync を待つ間にゲームのループへ手が戻り、解く道（ゲームの中で読んだバイト）が止まる形のまま書けない。
var fgeDecodeGlContext = null;
var fgeDecodeReadFramebuffer = null;
function fgeDecodeGl() {
  if (fgeGl) return fgeGl;
  if (fgeDecodeGlContext === null) {
    fgeDecodeGlContext = new OffscreenCanvas(1, 1).getContext("webgl2", { premultipliedAlpha: false });
    if (!fgeDecodeGlContext) throw new Error("絵を解く WebGL2 の文脈を取れない");
    fgeDecodeGlContext.pixelStorei(fgeDecodeGlContext.UNPACK_COLORSPACE_CONVERSION_WEBGL, fgeDecodeGlContext.NONE);
  }
  return fgeDecodeGlContext;
}
function fgeBitmapArgb(bitmap, gl) {
  gl = gl || fgeDecodeGl();
  var w = bitmap.width, h = bitmap.height;
  var before = gl.getParameter(gl.TEXTURE_BINDING_2D);
  var texture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, texture);
  gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, bitmap);
  var argb = new Int32Array(w * h);
  var read = fgeReadGlTextureArgb(texture, w, h, argb, gl);
  gl.bindTexture(gl.TEXTURE_2D, before);
  gl.deleteTexture(texture);
  return read ? { error: "", width: w, height: h, argb: argb } : fgeDecodeFailed("読み戻しの FBO が不完全");
}

function fgeImageTypeOfBytes(bytes) {
  var head = bytes[0] & 255;
  return head === 0x89 ? "image/png" : head === 0xff ? "image/jpeg" : head === 0x52 ? "image/webp" : "application/octet-stream";
}

var fgeDecoded = null;
var fgeDecodeCount = 0;
function fgeDecodeImage(bytes, done) {
  var label = "[loadtime] decode " + (++fgeDecodeCount) + "（" + bytes.length + " バイト）";
  var began = performance.now();
  if (fgeDecodeTimes !== null) console.time(label);
  var finish = function (result) {
    fgeDecoded = result;
    if (fgeDecodeTimes !== null) {
      console.timeEnd(label);
      fgeDecodeTimes.count++;
      fgeDecodeTimes.ms += performance.now() - began;
    }
    done();
  };
  // WhyNot: 型を空にしない — 中身から形式を見分けるのに頼ると、ブラウザによって WebP を絵と見なさない恐れがある。ゲームが読むバイトに道は無いので頭のバイトで決める。
  var type = fgeImageTypeOfBytes(bytes);
  // WhyNot: .then(...).catch(...) の形にしない — done() の先で走るゲームの例外まで受けて、解読の失敗として 2 回目の done() を呼ぶ。
  createImageBitmap(new Blob([bytes], { type: type }), { premultiplyAlpha: "none", colorSpaceConversion: "none" }).then(function (bitmap) {
    var result;
    try { result = fgeBitmapArgb(bitmap); } catch (e) { result = fgeDecodeFailed(e && e.message || e); }
    bitmap.close();
    finish(result);
  }, function (e) { finish(fgeDecodeFailed(e && e.message || e)); });
}

// ── canvas ──
var fgeCanvas = null;
var fgeCaptureFrame = fgeSwitches.capture;
var fgeCaptureDesign = null;
var fgeDrawnFrames = 0;
function fgeFrameDrawn() {
  if (fgeCaptureFrame <= 0 || ++fgeDrawnFrames !== fgeCaptureFrame) return;
  var w = fgeGl.drawingBufferWidth, h = fgeGl.drawingBufferHeight;
  var rgba = new Uint8Array(w * h * 4);
  fgeGl.bindFramebuffer(fgeGl.FRAMEBUFFER, null);
  fgeGl.readPixels(0, 0, w, h, fgeGl.RGBA, fgeGl.UNSIGNED_BYTE, rgba);
  var text = "";
  for (var i = 0; i < rgba.length; i += 8192) text += String.fromCharCode.apply(null, rgba.subarray(i, i + 8192));
  var info = fgeGl.getExtension("WEBGL_debug_renderer_info");
  var shot = { width: w, height: h, rgba: btoa(text), origin: "bottom-left",
               renderer: info ? fgeGl.getParameter(info.UNMASKED_RENDERER_WEBGL) : fgeGl.getParameter(fgeGl.VERSION) };
  window.fgeCapture = function () { return shot; };
  window.fgeCaptureReady = true;
}

// WebGPU で描く頁の旗 capture:<n>: n コマ目の画素は wasm が中間の texture から読み、ここへ置く（下の行から・fgeFrameDrawn と同じ形）。
// WhyNot: 中間の texture の alpha をそのまま渡さない — canvas は opaque（WebGL2 の alpha: false と同じ）で、見える絵の alpha はいつも 1。
function fgePublishCapture(rgba, w, h, renderer) {
  for (var a = 3; a < rgba.length; a += 4) rgba[a] = 255;
  var text = "";
  for (var i = 0; i < rgba.length; i += 8192) text += String.fromCharCode.apply(null, rgba.subarray(i, i + 8192));
  var shot = { width: w, height: h, rgba: btoa(text), origin: "bottom-left", renderer: renderer };
  window.fgeCapture = function () { return shot; };
  window.fgeCaptureReady = true;
}

// ── WebGPU の pass の命令の列（BrowserObjects.BrowserRenderPass が end で 1 回だけ渡す）──
// 命令の番号と並びは BrowserRenderPass と組。物の番号は 0 以上なら fgePassObjs（pass ごとに頭から振り直す）・負なら fgeGpuObjs（buffer・pipeline の一生の表）。
var fgePassObjs = [];
var fgeGpuObjs = [];
var fgeGpuFree = [];
function fgePassObj(i) { return i >= 0 ? fgePassObjs[i] : fgeGpuObjs[-1 - i]; }
var fgePassBits = new Int32Array(6);
var fgePassFloats = new Float32Array(fgePassBits.buffer);
function fgeRunPass(pass, ops, count, end) {
  var o = fgePassObj, f = fgePassFloats, bits = fgePassBits;
  var u32 = null;
  for (var i = 0; i < count;) {
    switch (ops[i]) {
      case 1: pass.setPipeline(o(ops[i + 1])); i += 2; break;
      case 2: pass.setBindGroup(ops[i + 1], o(ops[i + 2])); i += 3; break;
      case 3: pass.setVertexBuffer(ops[i + 1], o(ops[i + 2]), ops[i + 3], ops[i + 4]); i += 5; break;
      case 4: pass.setIndexBuffer(o(ops[i + 1]), ops[i + 2] === 0 ? "uint16" : "uint32", ops[i + 3], ops[i + 4]); i += 5; break;
      case 5:
        for (var k = 0; k < 6; k++) bits[k] = ops[i + 1 + k];
        pass.setViewport(f[0], f[1], f[2], f[3], f[4], f[5]); i += 7; break;
      case 6: pass.setScissorRect(ops[i + 1], ops[i + 2], ops[i + 3], ops[i + 4]); i += 5; break;
      case 7: pass.setStencilReference(ops[i + 1]); i += 2; break;
      case 8: pass.draw(ops[i + 1], ops[i + 2], ops[i + 3], ops[i + 4]); i += 5; break;
      case 9: pass.drawIndexed(ops[i + 1], ops[i + 2], ops[i + 3], ops[i + 4], ops[i + 5]); i += 6; break;
      case 10:
        if (u32 === null) u32 = new Uint32Array(ops.buffer, ops.byteOffset, ops.length);
        pass.setBindGroup(ops[i + 1], o(ops[i + 2]), u32, i + 4, ops[i + 3]); i += 4 + ops[i + 3]; break;
      default: throw new Error("fgeRunPass: 知らない命令 " + ops[i] + "（" + i + " 番目）");
    }
  }
  if (end) pass.end();
}

// ── 描き手の選び分け（既定は WebGPU・?fge=webgl2 か ?fge=gl で WebGL2）──
// WhyNot: navigator.gpu の無い頁で WebGPU を頼まない — wasm は WebGPU を知らないブラウザでも読めるが、頼めば GL へ戻すまでに一手間かかる。
var fgeBackendFallbackKey = "fge-backend-fallback";
var fgeAskedWebGl2 = fgeSwitches.backend === "webgl2";
var fgeWantWebGpu = !fgeAskedWebGl2 && !!navigator.gpu;
var fgeWebGpuTaken = false;
(function () {
  var why = null;
  try {
    why = sessionStorage.getItem(fgeBackendFallbackKey);
    if (why) sessionStorage.removeItem(fgeBackendFallbackKey);
  } catch (e) { /* sessionStorage を使えない頁 */ }
  if (why) console.warn("[backend] 前の頁で WebGPU を使えなかった: " + why + " — WebGL2 で開き直した");
  else if (fgeAskedWebGl2) console.log("[backend] webgl2: 頁の旗（?fge=webgl2）で選んだ");
  else if (!navigator.gpu) console.warn("[backend] WebGPU を使えない: このブラウザには navigator.gpu が無い — WebGL2 で起動する");
})();

// canvas の WebGL2 の文脈を取る（GL の道の頭）。
function fgeInitWebGl2() {
  // alpha を持たない（ページの背景が透けない）・MSAA を切る（ドット絵がにじまない）・ステンシルを取る（多角形のマスク）。
  fgeGl = fgeCanvas.getContext("webgl2", { alpha: false, antialias: false, stencil: true, depth: true, premultipliedAlpha: false, preserveDrawingBuffer: false });
  if (!fgeGl) throw new Error("このブラウザは WebGL2 を使えない");
  fgeGl.getExtension("EXT_color_buffer_float");
  fgeGl.pixelStorei(fgeGl.UNPACK_COLORSPACE_CONVERSION_WEBGL, fgeGl.NONE);
  // WhyNot: 行の揃えを既定の 4 のままにしない — 字の距離場（1 画素 1 バイト）は行を詰めて渡すので、幅が 4 の倍数でないと texImage2D が足りないと言って断る。
  fgeGl.pixelStorei(fgeGl.UNPACK_ALIGNMENT, 1);
  if (!fgeSwitches.glcheck) fgeGlCacheStats = fgeCacheGlState(fgeGl);
  fgeGl = fgeCheckedGl(fgeGl);
  // 人の決定（コンテキストロスト）: 戻すのは頁の読み直しとセーブから。
  // WhyNot: 入力の配線（fgeWireInput）の中に置かない — 押す前に main を呼ぶ頁は押すまで配線しないので、押す前に失った文脈を誰も受けない。
  // WhyNot: 頁の起動の道（fgeBoot）に置かない — WebGPU から WebGL2 へ落ちる道（fgeFallbackToWebGl2）が通らず、落ちた先の文脈の受け手が無い。
  fgeCanvas.addEventListener("webglcontextlost", function (e) {
    e.preventDefault();
    fgeError("画面の描き先（WebGL）が失われました。頁を読み直すと、最後のセーブから続けられます。");
  });
}

// WebGPU を使えなかった時: 理由を console に出して WebGL2 の文脈を取る。canvas が既に webgpu の文脈を持っていれば同じ canvas から WebGL2 は取れないので、
// ?fge= に webgl2 を足した URL で開き直し（理由は sessionStorage に残して開き直した頁でも出す）、偽を返す。
// WhyNot: canvas を作り直して続けない — 入力と大きさの購読を全部付け直すことになる。
// WhyNot: 開き直す URL を webgl2 の語なしで作らない — 既定が WebGPU なので、無いと同じ所で落ちて開き直しを繰り返す。
// WhyNot: 起動の前に全部を判定しない — device と WGSL の pipeline は wasm の main の中で作るまで落ちるか分からない。
// 準備（webgpu の文脈を取る前）で落ちればその場で WebGL2 を取り、取った後に落ちた時だけ開き直す。
function fgeFallbackToWebGl2(reason) {
  console.warn("[backend] WebGPU を使えない: " + reason + " — WebGL2 で起動する");
  if (window.fgeWebGpuTaken) {
    try { sessionStorage.setItem(fgeBackendFallbackKey, reason); } catch (e) { /* sessionStorage を使えない頁 */ }
    var url = new URL(location.href);
    url.search = fgeSearchWithWord(url.search, "webgl2", "backend");
    location.replace(url.toString());
    return false;
  }
  fgeInitWebGl2();
  return true;
}

// 起動の前に解いた ImageBitmap を copyExternalImageToTexture で GPU へ写し、buffer へ行を row バイトずつで写す命令を submit する（待たない）。
// 返すのは誤りの文（無ければ空）。読み戻しは wasm の側の readBuffer が待って読む。
// WhyNot: GPUTextureUsage などの大域の名前を書かない — WebGPU の無いブラウザで js を読む時に落ちないよう、数で書く。
function fgeCopyImageBitmap(device, path, buffer, row) {
  var bmp = fgeImages.get(fgeNormPath(path));
  if (!bmp) return "ImageBitmap が無い";
  var w = bmp.width, h = bmp.height;
  var texture = device.createTexture({ size: [w, h], format: "rgba8unorm", usage: 0x01 | 0x02 | 0x10 });
  device.queue.copyExternalImageToTexture({ source: bmp }, { texture: texture, premultipliedAlpha: false }, [w, h]);
  var encoder = device.createCommandEncoder();
  encoder.copyTextureToBuffer({ texture: texture }, { buffer: buffer, bytesPerRow: row }, [w, h]);
  device.queue.submit([encoder.finish()]);
  texture.destroy();
  return "";
}

// 3D の場面の絵（key = fgePlatformKey の字）の ImageBitmap。
function fgePlatformBitmap(key) { return fgeImages.get(key.slice(0, key.lastIndexOf("@"))); }
// 3D の場面の絵を width × height の ImageBitmap で持っているか（閉じた bitmap は幅が 0）。
function fgeHasPlatformImage(key, width, height) {
  var bmp = fgePlatformBitmap(key);
  return !!bmp && bmp.width === width && bmp.height === height;
}
// 3D の場面の絵を texture のレベル 0 へ写す（fgeTexImagePlatform の WebGPU の版）。絵が無い・大きさが texture と違う・同期に投げたら偽。
// 知らせは呼ぶ側（WebGpuMaterials）が絵ごとに 1 回だけ出す。
function fgeCopyPlatformImage(device, key, texture) {
  var bmp = fgePlatformBitmap(key);
  if (!bmp || bmp.width !== texture.width || bmp.height !== texture.height) return false;
  try {
    device.queue.copyExternalImageToTexture({ source: bmp }, { texture: texture, premultipliedAlpha: false }, [bmp.width, bmp.height]);
    return true;
  } catch (e) {
    console.warn("[fge] 絵 " + key + " を写せない: " + (e && e.message || e));
    return false;
  }
}

// 人の決定（device lost）: WebGL の文脈を失った時と同じく、戻すのは頁の読み直しとセーブから。
function fgeWatchDeviceLost(device) {
  device.lost.then(function (info) {
    if (info && info.reason === "destroyed") return;
    fgeError("画面の描き先（WebGPU）が失われました。頁を読み直すと、最後のセーブから続けられます。");
  });
}

// 解像度を変えると描画先を作り直すため、短い停止やタブ復帰には反応しない。
function fgeResolutionController() {
  var last = null, elapsed = 0, frames = 0, slow = 0, fast = 0;
  return function (now, paused, scale) {
    var dt = last === null ? 0 : now - last;
    last = paused ? null : now;
    if (paused || dt > 250) {
      elapsed = frames = slow = fast = 0;
      return scale;
    }
    if (dt <= 0) return scale;
    elapsed += dt;
    frames++;
    if (elapsed < 2000) return scale;
    var fps = 1000 * frames / elapsed;
    elapsed = frames = 0;
    slow = fps < 48 ? slow + 1 : 0;
    fast = fps > 58 ? fast + 1 : 0;
    var next = scale;
    if (slow >= 2) next = 0.75;
    if (fast >= 6) next = 1;
    if (next !== scale) last = null;
    if (next !== scale) slow = fast = 0;
    return next;
  };
}
var fgeRenderScale = 1;
var fgeAdaptive = null;
function fgeAdaptFrame() {
  var next = fgeAdaptive(performance.now(), document.hidden || fgeBootShown, fgeRenderScale);
  if (next === fgeRenderScale) return;
  fgeRenderScale = next;
  fgeResizeCanvas();
}

function fgeResizeCanvas() {
  if (fgeCaptureFrame > 0 && fgeCaptureDesign !== null) {
    if (fgeCanvas.width !== fgeCaptureDesign.w || fgeCanvas.height !== fgeCaptureDesign.h) {
      fgeCanvas.width = fgeCaptureDesign.w;
      fgeCanvas.height = fgeCaptureDesign.h;
    }
    return;
  }
  var dpr = (window.devicePixelRatio || 1) * fgeRenderScale;
  var rect = fgeCanvas.getBoundingClientRect();
  var w = Math.max(1, Math.round(rect.width * dpr));
  var h = Math.max(1, Math.round(rect.height * dpr));
  if (fgeCanvas.width !== w || fgeCanvas.height !== h) { fgeCanvas.width = w; fgeCanvas.height = h; }
}
function fgeCanvasWidth() { return fgeCanvas.width; }
function fgeCanvasHeight() { return fgeCanvas.height; }
function fgeSetCursor(css) { fgeCanvas.style.cursor = css; }

// WhyNot: いつも次のイベントまで待たない — メニューの Enter で選んだ時、もう 1 回押すまで入らない。操作の直後（userActivation）ならその場で行う。
var fgeFullscreenWanted = null;
function fgeRequestFullscreen(on) {
  if (on === !!document.fullscreenElement) { fgeFullscreenWanted = null; return; }
  fgeFullscreenWanted = on;
  if (navigator.userActivation && navigator.userActivation.isActive) fgeApplyFullscreen();
}
function fgeApplyFullscreen() {
  if (fgeFullscreenWanted === null) return;
  var on = fgeFullscreenWanted;
  fgeFullscreenWanted = null;
  try {
    // WhyNot: 断られた要求を捨てない — WebLayer は同じ値を頼み直さないので、次のキーか pointer で試し直す。
    var retry = function () { if (fgeFullscreenWanted === null) fgeFullscreenWanted = on; };
    if (on && document.documentElement.requestFullscreen) document.documentElement.requestFullscreen().catch(retry);
    if (!on && document.exitFullscreen && document.fullscreenElement) document.exitFullscreen().catch(retry);
  } catch (e) { fgeFullscreenWanted = on; }
}

// ── キーと pointer ──
var fgeKeys = Object.create(null);
var fgeLatch = Object.create(null);
var fgeFrameLatch = Object.create(null);
// パッドが押しているキー。指ごとの押しから fgePadSync が毎回作り直す。
// WhyNot: fgeKeys に混ぜない — キーボードの keyup や blur の全部離すで、指を置いたままのボタンが離れる。
var fgePadHeld = Object.create(null);
var fgePointer = { x: 0, y: 0, dx: 0, dy: 0, wheel: 0, touch: false,
                   buttons: [false, false, false], latch: [false, false, false], frameLatch: [false, false, false] };
function fgeKeyDown(code) { return !!(fgeKeys[code] || fgePadHeld[code] || fgeFrameLatch[code]); }
function fgePointerDown(button) { return !!(fgePointer.buttons[button] || fgePointer.frameLatch[button]); }
var fgeFrameNo = 0;
function fgeBeginFrame() {
  fgeFrameNo++;
  if (fgeAdaptive) fgeAdaptFrame();
  if (fgeMissingWaitOpen !== null) fgeMissingWaitOpen.frames = fgeFrameNo - fgeMissingWaitOpen.firstFrame;
  if (fgeUsedAssets !== null) fgeUsedAssets.frame++;
  fgeFrameLatch = fgeLatch;
  fgeLatch = Object.create(null);
  if (fgeTouchShown !== null) fgeTouchShown.frames = (fgeTouchShown.frames || 0) + 1;
  fgeTouchClickNext();
  fgePointer.frameLatch = fgePointer.latch;
  fgePointer.latch = [false, false, false];
}
function fgeReleaseAll() {
  fgeKeys = Object.create(null);
  fgePointer.buttons = [false, false, false];
  fgePointer.dx = 0;
  fgePointer.dy = 0;
}
// ページがスクロールする・ブラウザの機能（Tab の移動・Firefox のクイック検索・ヘルプ・読み直し）が動くキー。F11 と F12 は残す。
var fgeSwallow = { ArrowUp: 1, ArrowDown: 1, ArrowLeft: 1, ArrowRight: 1, Space: 1, Tab: 1, Backspace: 1, PageUp: 1, PageDown: 1,
                   Home: 1, End: 1, Slash: 1, Quote: 1, F1: 1, F3: 1, F5: 1, F7: 1 };

// ── 指の端末（パッド・タップ・ジェスチャー）──
// 束の web の設定（bin/fge export-web が project.json の web から作る。キーは KeyboardEvent.code に解いてある）。
var fgeWeb = { virtualPad: null, touchGestures: null, orientation: "any" };
// 主な pointer が指の端末か。?fge=touch|mouse で上書きできる（PC で指の並べ方を確かめる時）。
var fgeCoarseQuery = window.matchMedia ? window.matchMedia("(pointer: coarse)") : null;
var fgeInputOverride = fgeSwitches.input || null;
function fgeIsCoarse() {
  if (fgeInputOverride) return fgeInputOverride === "touch";
  return !!(fgeCoarseQuery && fgeCoarseQuery.matches);
}
// 端末の区分の材料（WebLayer が Display.sizeClassOf で区分にする）。起動の時に 1 回だけ測る。
// WhyNot: 毎コマ測らない — 区分は World の当たりの並べ方も変えるので、回す・アドレスバーが出入りするたびに変わってはいけない。
//   pointer: coarse も同じで、遊んでいる間にマウスをつないでも区分は変えない（パッドの出し入れだけがライブ）。
// WhyNot: 端末の画面（screen）だけで測らない — 分割画面や折りたたみを開いた時は、窓の方が小さい。
// WhyNot: 0 を拾わない — 裏のタブや iframe で innerWidth が 0 のまま測ると、どの端末も Small になる。
var fgeCoarseAtBoot = fgeIsCoarse();
var fgeScreenShortSide = (function () {
  var sides = [screen.width, screen.height, innerWidth, innerHeight].filter(function (v) { return v > 0; });
  return sides.length ? Math.min.apply(null, sides) : 1000;
})();
var fgeSizeOverride = fgeSwitches.size;

// 縦の design を選ぶか（WebLayer が起動の時に 1 回だけ聞く）。?fge=portrait|landscape があればそれ（PC で縦を確かめる時）、
// 無ければスマホ（区分 Small と同じ: 指の端末で短い辺が 600 CSS px 未満・?fge=small）で、今の画面が縦長か。
// WhyNot: マウスの端末で窓が縦長なだけでは縦にしない — PC で開発者の道具を横に付けた窓や縦置きのモニタで、横の画面が変わってしまう。
// WhyNot: タブレットを縦に持った時は縦にしない — 縦の design の下限（9:16）より太い 3:4 の画面で左右に帯が出て、横の design の時と見た目が大きく変わる。
var fgeOrientationOverride = fgeSwitches.orientation;
function fgeWantsPortrait() {
  if (fgeOrientationOverride) return fgeOrientationOverride === "portrait";
  var phone = fgeSizeOverride ? fgeSizeOverride === "small" : (fgeCoarseAtBoot && fgeScreenShortSide < 600);
  return phone && innerHeight > innerWidth;
}
// 縦の design の時の描き先の大きさ（CSS px）。class を付けて切り欠きの内側へ寄せてから測る（測った比と描き先の比をそろえる）。
// WhyNot: パッドの時に canvas を測らない — 縦持ちのパッドの canvas は design の比から高さが決まるので、比を決める前の大きさにならない。
var fgePortraitBox = { w: 0, h: 0 };
function fgePreparePortraitView() {
  document.body.classList.add("fge-portrait-design");
  var r = fgeCanvas.getBoundingClientRect();
  var w = r.width > 0 ? r.width : innerWidth;
  var h = r.height > 0 ? r.height : innerHeight;
  if (document.body.classList.contains("fge-pad-on")) {
    var pad = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--fge-pad-min")) || 0;
    h = Math.max(1, innerHeight - pad);
  }
  fgePortraitBox = { w: w, h: h };
}
// 縦の design で起動すると決めた後: 描き先の比を縦の design にし、回した時は「縦にしてください」を出す。
function fgeUsePortraitDesign(aspect) {
  document.documentElement.style.setProperty("--fge-aspect", String(aspect));
  fgeWeb.orientation = "portrait";
  fgeApplyLayout();
  fgeResizeCanvas();
}
// スマホ横持ち時に左右の黒帯ゼロのワイド design を使うか（?fge=landscape でも強制可）。
function fgeWantsLandscape() {
  if (fgeOrientationOverride) return fgeOrientationOverride === "landscape";
  var phone = fgeSizeOverride ? fgeSizeOverride === "small" : (fgeCoarseAtBoot && fgeScreenShortSide < 600);
  return phone && innerWidth >= innerHeight;
}
function fgeLandscapeViewWidth() {
  return Math.max(innerWidth || 0, innerHeight || 0, 1);
}
function fgeLandscapeViewHeight() {
  return Math.max(Math.min(innerWidth || 0, innerHeight || 0), 1);
}
function fgeUseLandscapeDesign(w, h) {
  document.documentElement.style.setProperty("--fge-aspect", String(w / Math.max(1, h)));
  fgeCaptureDesign = { w: w, h: h };
  fgeApplyLayout();
  fgeResizeCanvas();
  fgePlacePad();
}

fgePointer.touch = fgeCoarseAtBoot;
var fgePad = { fingers: new Map(), targets: [], dpad: null, stick: null, placed: [] };
function fgePadSync() {
  var held = Object.create(null);
  fgePad.fingers.forEach(function (f) { if (f.code) held[f.code] = true; });
  for (var code in held) if (!fgePadHeld[code]) fgeLatch[code] = true;
  fgePadHeld = held;
  fgePad.targets.forEach(function (t) { t.el.classList.toggle("on", !!held[t.code]); });
  fgeStickDraw();
}

// 画面のスティック（web.virtualPad.stick）。左のゾーンに指を置いた所が台の中心になり（floating）、そこからのずれを
// 実機のパッドの左スティックと同じ生の軸（-1..1・右と下が正・長さは 1 で頭打ち）にする。遊びは Flix の側の GamepadMap.stickOf が外す。
// WhyNot: 台を決まった位置に置かない — 端末の大きさと持ち方で親指の届く所が違い、台の外を押した指が空振りする。
function fgeStickFinger() {
  var found = null;
  fgePad.fingers.forEach(function (f) { if (f.kind === "stick") found = f; });
  return found;
}
function fgeStickAxes(f) {
  var x = (f.x - f.cx) / f.radius, y = (f.y - f.cy) / f.radius;
  var len = Math.sqrt(x * x + y * y);
  return len > 1 ? { x: x / len, y: y / len } : { x: x, y: y };
}
function fgeStickDraw() {
  var s = fgePad.stick;
  if (!s) return;
  var f = fgeStickFinger();
  s.el.classList.toggle("on", !!f);
  if (!f) { s.el.style.transform = ""; s.knob.style.transform = ""; return; }
  var a = fgeStickAxes(f);
  s.el.style.transform = "translate(" + (f.cx - f.restX) + "px, " + (f.cy - f.restY) + "px)";
  s.knob.style.transform = "translate(" + a.x * f.radius + "px, " + a.y * f.radius + "px)";
}
function fgeStickBegin(f, x, y) {
  var r = fgePad.stick.el.getBoundingClientRect();
  f.kind = "stick";
  f.restX = r.left + r.width / 2;
  f.restY = r.top + r.height / 2;
  f.radius = Math.max(1, r.width * 0.4);
  // WhyNot: 置き場所を書いたスティックを指の所へ動かさない — ゲームの HUD が同じ所に台の絵を描いていて、台だけがずれて見える。
  f.cx = fgePad.stick.fixed ? f.restX : x;
  f.cy = fgePad.stick.fixed ? f.restY : y;
  f.x = x;
  f.y = y;
}

// 1 台目のパッドの軸 index の生の値（fge.web.Gamepads.axis が読む）。画面のスティックに指が載っている間は、左スティック（0・1）はそちら。
// WhyNot: 大きい方を採らない — 指を中心に置いたまま実機のパッドを倒すと、指を離していないのに歩き出す。
function fgeGamepadAxis(index) {
  var f = fgePad.stick && index < 2 ? fgeStickFinger() : null;
  if (f) {
    var a = fgeStickAxes(f);
    return index === 0 ? a.x : a.y;
  }
  var list = (navigator.getGamepads ? navigator.getGamepads() : []) || [];
  for (var i = 0; i < list.length; i++) {
    var g = list[i];
    if (g && g.connected) { var v = g.axes[index]; return (typeof v === "number" && isFinite(v)) ? v : 0; }
  }
  return 0;
}
function fgePadReleaseAll() { fgePad.fingers.clear(); fgePadSync(); }

// 十字キーの向き。中心の不感帯の中は無し、今の向きの軸は他の軸が 1.2 倍を超えるまで保つ（斜めで向きがばたつかない）。
function fgeDpadDir(prev, x, y) {
  var r = fgePad.dpad.el.getBoundingClientRect();
  var dx = x - (r.left + r.width / 2), dy = y - (r.top + r.height / 2);
  var dead = r.width * 0.5 * 0.25;
  if (dx * dx + dy * dy < dead * dead) return null;
  var ax = Math.abs(dx), ay = Math.abs(dy);
  var wasH = prev === "left" || prev === "right", wasV = prev === "up" || prev === "down";
  var horizontal = wasH ? ax * 1.2 >= ay : wasV ? ax > ay * 1.2 : ax >= ay;
  return horizontal ? (dx < 0 ? "left" : "right") : (dy < 0 ? "up" : "down");
}
function fgePadButtonAt(x, y) {
  var best = null, bestD = Infinity;
  fgePad.targets.forEach(function (t) {
    if (t.dir) return;
    var r = t.el.getBoundingClientRect();
    var slop = 12;
    if (x < r.left - slop || x > r.right + slop || y < r.top - slop || y > r.bottom + slop) return;
    var cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    var d = (x - cx) * (x - cx) + (y - cy) * (y - cy);
    if (d < bestD) { bestD = d; best = t; }
  });
  return best;
}
function fgeInDpad(x, y) {
  if (!fgePad.dpad) return false;
  var r = fgePad.dpad.el.getBoundingClientRect();
  var slop = 24;
  return x >= r.left - slop && x <= r.right + slop && y >= r.top - slop && y <= r.bottom + slop;
}
function fgePadAim(f, x, y) {
  if (f.kind === "stick") {
    f.x = x;
    f.y = y;
  } else if (f.kind === "dpad") {
    f.dir = fgeDpadDir(f.dir, x, y);
    f.code = f.dir ? fgePad.dpad.codes[f.dir] : null;
  } else {
    var t = fgePadButtonAt(x, y);
    f.code = t ? t.code : null;
  }
}

function fgeMakeStick(fixed) {
  var base = document.createElement("div");
  base.className = "fge-stick";
  var knob = document.createElement("div");
  knob.className = "fge-stick-knob";
  base.appendChild(knob);
  fgePad.stick = { el: base, knob: knob, fixed: fixed };
  return base;
}
function fgeMakePadButton(b, i) {
  var el = document.createElement("div");
  el.className = "fge-pad-button fge-pad-button-" + i;
  el.textContent = b.label;
  fgePad.targets.push({ el: el, code: b.code, dir: null });
  return el;
}
// 置き場所を書いた物は、それぞれが指を受ける 1 枚（丸より fgePlaceSlop だけ広い）として canvas の上に重ねる。
var fgePlaceSlop = 12;
function fgePlaceZone(pad, child, place) {
  var zone = document.createElement("div");
  zone.className = "fge-pad-place" + (place.visible ? "" : " fge-pad-ghost");
  child.style.inset = fgePlaceSlop + "px";
  zone.appendChild(child);
  pad.appendChild(zone);
  fgePad.placed.push({ zone: zone, place: place });
  return zone;
}
var fgePadBaseCfg = null;
var fgePadActivePreset = "";
var fgePadGlobalLiftWired = false;
function fgeEnsureGlobalPadLift() {
  if (fgePadGlobalLiftWired) return;
  fgePadGlobalLiftWired = true;
  var lift = function (e) { if (fgePad.fingers.delete(e.pointerId)) fgePadSync(); };
  window.addEventListener("pointerup", lift);
  window.addEventListener("pointercancel", lift);
  window.addEventListener("pointermove", function (e) {
    var f = fgePad.fingers.get(e.pointerId);
    if (f && f.kind === "stick") { f.x = e.clientX; f.y = e.clientY; fgeStickDraw(); }
  });
}

function fgeSetTouchPreset(name) {
  if (!fgePadBaseCfg || !fgePadBaseCfg.presets) return;
  var key = name && fgePadBaseCfg.presets[name] ? name : "";
  if (key === fgePadActivePreset) return;
  var nextCfg = key ? fgePadBaseCfg.presets[key] : fgePadBaseCfg;
  // 消えたボタン・スティックの指だけを離し、残るボタンの押しっぱなし指は維持する
  var nextCodes = new Set();
  (nextCfg.buttons || []).forEach(function (b) { if (b.code) nextCodes.add(b.code); });
  if (nextCfg.dpad) Object.keys(nextCfg.dpad).forEach(function (d) { if (nextCfg.dpad[d]) nextCodes.add(nextCfg.dpad[d]); });
  fgePad.fingers.forEach(function (info, pid) {
    if (info.kind === "stick") {
      if (!nextCfg.stick) fgePad.fingers.delete(pid);
    } else if (info.kind === "dpad") {
      if (!nextCfg.dpad || (info.code && !nextCodes.has(info.code))) fgePad.fingers.delete(pid);
    } else if (info.code && !nextCodes.has(info.code)) {
      fgePad.fingers.delete(pid);
    }
  });
  fgePadActivePreset = key;
  var pad = document.getElementById("fge-pad");
  if (pad) pad.innerHTML = "";
  fgePad.targets = []; fgePad.dpad = null; fgePad.stick = null; fgePad.placed = [];
  fgeBuildPad(nextCfg, true);
  fgePlacePad();
  fgePadSync();
}

function fgeBuildPad(cfg, isPresetRebuild) {
  fgeEnsureGlobalPadLift();
  if (!isPresetRebuild) {
    fgePadBaseCfg = cfg;
    fgePadActivePreset = "";
  }
  var pad = document.getElementById("fge-pad");
  var placed = !!cfg.stickPlace || (cfg.buttons || []).some(function (b) { return !!b.place; });
  if (placed) {
    // bin/fge export-web が「全部に置き場所」か「どれにも無い」かを確かめてある。
    var zones = [];
    if (cfg.stick) {
      if (cfg.floatingStick) {
        var floatLeft = document.createElement("div");
        floatLeft.style.cssText = "position:fixed;left:0;top:0;width:50vw;height:100vh;pointer-events:auto;touch-action:none;";
        floatLeft.appendChild(fgeMakeStick(false));
        pad.appendChild(floatLeft);
        zones.push({ el: floatLeft, stick: true });
      } else {
        zones.push({ el: fgePlaceZone(pad, fgeMakeStick(true), cfg.stickPlace), stick: true });
      }
    }
    (cfg.buttons || []).forEach(function (b, i) {
      zones.push({ el: fgePlaceZone(pad, fgeMakePadButton(b, i), b.place), stick: false });
    });
    zones.forEach(function (z) { fgePadListen(z.el, z.stick); });
    return;
  }
  var left = document.createElement("div");
  left.className = "fge-pad-zone fge-pad-left";
  var right = document.createElement("div");
  right.className = "fge-pad-zone fge-pad-right";
  if (cfg.dpad) {
    var dpad = document.createElement("div");
    dpad.className = "fge-dpad";
    fgePad.dpad = { el: dpad, codes: cfg.dpad };
    [["up", "▲"], ["left", "◀"], ["right", "▶"], ["down", "▼"]].forEach(function (d) {
      var arm = document.createElement("div");
      arm.className = "fge-dpad-arm fge-dpad-" + d[0];
      arm.textContent = d[1];
      dpad.appendChild(arm);
      fgePad.targets.push({ el: arm, code: cfg.dpad[d[0]], dir: d[0] });
    });
    left.appendChild(dpad);
  }
  if (cfg.stick) left.appendChild(fgeMakeStick(false));
  var buttons = document.createElement("div");
  buttons.className = "fge-pad-buttons";
  (cfg.buttons || []).forEach(function (b, i) { buttons.appendChild(fgeMakePadButton(b, i)); });
  right.appendChild(buttons);
  pad.appendChild(left);
  pad.appendChild(right);
  fgePadListen(left, true);
  fgePadListen(right, false);
}
// stickZone: このゾーンで最初に置いた指がスティックを掴む。
function fgePadListen(zone, stickZone) {
  zone.addEventListener("pointerdown", function (e) {
    e.preventDefault();
    fgeNotePointer(e);
    // WhyNot: 暗黙の capture を当てにしない — マウスで確かめる時は capture されず、指を滑らせた後の move が帯の外へ逃げる。
    try { zone.setPointerCapture(e.pointerId); } catch (err) { /* 押し終えた指 */ }
    var f = { kind: fgeInDpad(e.clientX, e.clientY) ? "dpad" : "button", dir: null, code: null };
    // WhyNot: 2 本目の指でスティックを掴み直さない — 1 本目の向きが途中で別の指の向きへ跳ぶ。2 本目はゾーンの中のボタンを探すだけ。
    if (stickZone && fgePad.stick && !fgeStickFinger()) fgeStickBegin(f, e.clientX, e.clientY);
    fgePadAim(f, e.clientX, e.clientY);
    fgePad.fingers.set(e.pointerId, f);
    fgePadSync();
  });
  zone.addEventListener("pointermove", function (e) {
    var f = fgePad.fingers.get(e.pointerId);
    if (!f) return;
    fgePadAim(f, e.clientX, e.clientY);
    fgePadSync();
  });
  var lift = function (e) { if (fgePad.fingers.delete(e.pointerId)) fgePadSync(); };
  zone.addEventListener("pointerup", lift);
  zone.addEventListener("pointercancel", lift);
  zone.addEventListener("lostpointercapture", lift);
}
// 置き場所（design px・角から丸の中心まで）を CSS px へ。design は canvas の中に縦横比を保って真ん中に収まる（描き手の余りの黒と同じ）。
function fgePlacePad() {
  if (!fgePad.placed.length || !fgeCaptureDesign) return;
  var r = fgeCanvas.getBoundingClientRect();
  var d = fgeCaptureDesign;
  var k = Math.min(r.width / d.w, r.height / d.h);
  var ox = r.left + (r.width - d.w * k) / 2, oy = r.top + (r.height - d.h * k) / 2;
  fgePad.placed.forEach(function (p) {
    var pl = p.place;
    var cx = pl.anchor === "TopRight" || pl.anchor === "BottomRight" ? d.w - pl.x : pl.x;
    var cy = pl.anchor === "BottomLeft" || pl.anchor === "BottomRight" ? d.h - pl.y : pl.y;
    var half = pl.size * k / 2 + fgePlaceSlop;
    p.zone.style.left = (ox + cx * k - half) + "px";
    p.zone.style.top = (oy + cy * k - half) + "px";
    p.zone.style.width = p.zone.style.height = (half * 2) + "px";
  });
}

// パッド・指の並べ方・向きの案内を、今の端末に合わせる（body の class で CSS が並べ替える）。
var fgeLastOrientation = null;
function fgeApplyLayout() {
  var coarse = fgeIsCoarse();
  var padOn = coarse && !!fgeWeb.virtualPad;
  var body = document.body;
  if (body.classList.contains("fge-pad-on") !== padOn) fgePadReleaseAll();
  body.classList.toggle("fge-touch", coarse);
  body.classList.toggle("fge-pad-on", padOn);
  body.classList.toggle("fge-pad-overlay", padOn && fgePad.placed.length > 0);
  body.classList.toggle("fge-want-landscape", fgeWeb.orientation === "landscape");
  body.classList.toggle("fge-want-portrait", fgeWeb.orientation === "portrait");
  // WhyNot: orientationchange を待たない — 発火の時にはまだ前の向きの大きさのままの端末がある。大きさの変化（resize）で見る。
  var orientation = innerWidth >= innerHeight ? "landscape" : "portrait";
  if (fgeLastOrientation !== null && orientation !== fgeLastOrientation) fgePadReleaseAll();
  fgeLastOrientation = orientation;
  if (padOn) fgePlacePad();
}

// canvas の上の指: 離した時にタップ（その位置のクリック）・縦のドラッグはホイール・横に払うとスワイプ・長押し。
// 縦のドラッグは、離した時に縦へ払った形なら swipeUp / swipeDown のキーも出す（ホイールは動かしている間に出したまま）。
// 横のドラッグの間は、マウスの左ボタンを押したまま動かすのと同じに見せる（横と決まった所で押し始め、位置は指に付いて動く。離すと押しも離れる）。
// スライダーを指で動かせるように。
// ゲームがマウスの取り込みを頼んでいる間（一人称の視点など）は、ドラッグは縦横とも取り込んだマウスの動きと同じに見せる（ホイール・払い・左ボタンにしない）。
// 長押しは、動かさずに fgeLongPressMs 以上置いてから離した時に出す（離した時のタップの代わり）。
// 動かさずに置いている間（ホイール・払い・長押しに決まる前）は、置いた所で左ボタンを押している状態にする（押した拍は離した時のまま）。
// 長押しのボタンで続けて何かをする形を指でも効かせる。置いている指が 2 本ならカーソルは後に置いた指の所。
// ジェスチャーを追うのは canvas に最初に置いた指 1 本。追っている間に置いた別の指は、タップ（大きく動かさずに離す）だけをクリックにする。
// WhyNot: isPrimary で選ばない — パッド（virtualPad）に置いた指が主な指になり、パッドを持ったまま押した canvas の指が全部捨てられる。
// WhyNot: 2 本目の指のドラッグ・払い・長押しを追わない — マウスの位置と左ボタンは 1 つしか無く、2 本のドラッグは 1 つのカーソルに混ざる。
var fgeTouchSlop = 16;
var fgeWheelStep = 40;
var fgeSwipeMin = 60;
var fgeLongPressMs = 650;
var fgeEdgeMargin = 24;
var fgeGesture = null;
var fgeExtraTaps = new Map();
var fgeTouchOrder = 0;
var fgeTouchHolding = false;
// 今押している状態として見せている指（fgeGesture か fgeExtraTaps の 1 つ）。frames = 見せたままコマが始まった回数。
var fgeTouchShown = null;
// 指の今の状態から、左ボタンの押している状態とカーソルを作り直す。
function fgeTouchSyncHold() {
  fgeTouchShown = null;
  if (fgeGesture && fgeGesture.mode === "swipe") { fgeTouchHolding = false; return; }
  // WhyNot: 視点のドラッグに入った後も左ボタンを押したままにしない — 置いた時の押しが残り、ドラッグの間ずっと押した扱いになる。
  if (fgeGesture && fgeGesture.mode === "look") { if (fgeTouchHolding) fgePointer.buttons[0] = false; fgeTouchHolding = false; return; }
  var best = null;
  if (fgeGesture && fgeGesture.mode === "tap" && !fgeGesture.held) best = fgeGesture;
  fgeExtraTaps.forEach(function (t) { if (!t.moved && (best === null || t.order > best.order)) best = t; });
  if (best !== null) {
    fgePointer.x = best.px;
    fgePointer.y = best.py;
    fgePointer.buttons[0] = true;
    fgeTouchHolding = true;
    fgeTouchShown = best;
  } else if (fgeTouchHolding) {
    // WhyNot: 指が押していない時に落とさない — マウスも付いた端末で、押したままのマウスの左ボタンが離れる。
    fgePointer.buttons[0] = false;
    fgeTouchHolding = false;
  }
}
// 同じコマに来た 2 つ目からのタップ。1 コマに 1 つずつ出す（frame#cursor と frame#mouseClicked は 1 つしか無い）。
var fgeTapQueue = [];
// 離したタップをクリックにするか。押している状態を見せたままコマが 2 回始まった指は、ゲームが押しを読んでいる。
// WhyNot: 読んだ押しをもう一度クリックにしない — 離した後のコマで押しが立ち直り、1 回のタップが 2 回の押しになる（開いた画面の下の物まで押す）。
// WhyNot: 1 回では見たことにしない — コマの始まりとゲームが押しを読む間に離しが来ると、ゲームは押しを 1 度も読まない。
function fgeTouchSeen(t) { return (t.frames || 0) >= 2; }
function fgeTouchClick(x, y) {
  if (fgePointer.latch[0] || fgeTapQueue.length > 0) { fgeTapQueue.push({ x: x, y: y }); return; }
  fgePointer.x = x;
  fgePointer.y = y;
  fgePointer.latch[0] = true;
}
function fgeTouchClickNext() {
  if (fgePointer.latch[0]) return;
  // クリックを出したコマの後は、置いたままの指の所へカーソルを戻す。
  if (fgeTapQueue.length === 0) { if (fgeTouchHolding) fgeTouchSyncHold(); return; }
  var t = fgeTapQueue.shift();
  fgePointer.x = t.x;
  fgePointer.y = t.y;
  fgePointer.latch[0] = true;
}
function fgeDropGesture(g) {
  if (g.timer) clearTimeout(g.timer);
  if (g.mode === "swipe") fgePointer.buttons[0] = false;
  if (fgeGesture === g) fgeGesture = null;
}
// 離した合図（pointerup・pointercancel）の来なかった指を捨てる。
function fgeTouchForget() {
  if (fgeGesture) fgeDropGesture(fgeGesture);
  fgeExtraTaps.clear();
  fgeTapQueue = [];
  fgeTouchSyncHold();
}
function fgeGestureKey(name) {
  var g = fgeWeb.touchGestures;
  return g && g[name] ? g[name] : null;
}
function fgeTapKey(code) { fgeLatch[code] = true; }
function fgeGestureDown(e, canvasXY) {
  // 主な指が置かれた時は、前の指が全部離れている。
  if (e.isPrimary) fgeTouchForget();
  if (fgeGesture) {
    // WhyNot: 横のドラッグ中に置いた指を受けない — 左ボタンを押したままのカーソルが 2 本目の指の所へ跳び、ドラッグしている物がそこへ飛ぶ。
    if (fgeGesture.mode === "swipe") return;
    fgeExtraTaps.set(e.pointerId, { x0: e.clientX, y0: e.clientY, px: canvasXY.x, py: canvasXY.y, moved: false, order: ++fgeTouchOrder });
    fgeTouchSyncHold();
    return;
  }
  var g = { id: e.pointerId, x0: e.clientX, y0: e.clientY, lastY: e.clientY, px: canvasXY.x, py: canvasXY.y, lastPx: canvasXY.x, lastPy: canvasXY.y,
            mode: "tap", wheelRest: 0, wheelSign: 0, timer: 0, held: false, order: ++fgeTouchOrder };
  if (fgeGestureKey("longPress")) {
    g.timer = setTimeout(function () {
      // WhyNot: 置いている間に出さない — スライダーのつまみに指を置いて少し止めてから動かすと、戻るが出て画面が閉じる。
      if (fgeGesture === g && g.mode === "tap") { g.held = true; fgeTouchSyncHold(); }
    }, fgeLongPressMs);
  }
  fgeGesture = g;
  fgeTouchSyncHold();
}
function fgeGestureMove(e, canvasXY) {
  var t = fgeExtraTaps.get(e.pointerId);
  if (t) {
    var tx = e.clientX - t.x0, ty = e.clientY - t.y0;
    if (!t.moved && tx * tx + ty * ty > fgeTouchSlop * fgeTouchSlop) { t.moved = true; fgeTouchSyncHold(); }
    return;
  }
  var g = fgeGesture;
  if (!g || g.id !== e.pointerId) return;
  var dx = e.clientX - g.x0, dy = e.clientY - g.y0;
  if (g.mode === "tap" && dx * dx + dy * dy > fgeTouchSlop * fgeTouchSlop) {
    // WhyNot: 取り込みの間は縦をホイールにしない — 視点を上下に向ける指が、開いていない一覧のホイールに化けて上下が回らない。
    g.mode = fgeMouseCapture.wanted ? "look" : Math.abs(dy) > Math.abs(dx) ? "scroll" : "swipe";
    if (g.timer) { clearTimeout(g.timer); g.timer = 0; }
    fgeTouchSyncHold();
  }
  if (g.mode === "swipe") {
    // WhyNot: 押した拍（latch）を立てない — 横に払っただけで、払い始めの所のボタンが押される。
    fgePointer.x = canvasXY.x;
    fgePointer.y = canvasXY.y;
    fgePointer.buttons[0] = true;
  }
  if (g.mode === "look" && document.hasFocus()) {
    fgePointer.dx += canvasXY.x - g.lastPx;
    fgePointer.dy += canvasXY.y - g.lastPy;
  }
  if (g.mode === "scroll") {
    // 指を下へ引くと上へ回したホイール（前の行へ）。1 回のドラッグの中で、最初に出た向きと逆の刻みは捨てる（開いた直後に閉じない）。
    g.wheelRest += (e.clientY - g.lastY) / fgeWheelStep;
    while (Math.abs(g.wheelRest) >= 1) {
      var sign = g.wheelRest > 0 ? 1 : -1;
      g.wheelRest -= sign;
      if (g.wheelSign === 0) g.wheelSign = sign;
      if (sign === g.wheelSign) fgePointer.wheel += sign;
    }
  }
  g.lastY = e.clientY;
  g.lastPx = canvasXY.x;
  g.lastPy = canvasXY.y;
}
function fgeGestureUp(e) {
  var t = fgeExtraTaps.get(e.pointerId);
  if (t) {
    fgeExtraTaps.delete(e.pointerId);
    fgeTouchSyncHold();
    // WhyNot: 横のドラッグ中はクリックにしない — 左ボタンを押したままのカーソルが 2 本目の指の所へ跳び、ドラッグしている物がそこへ飛ぶ。
    if (!t.moved && !(fgeGesture && fgeGesture.mode === "swipe") && !fgeTouchSeen(t)) fgeTouchClick(t.px, t.py);
    return;
  }
  var g = fgeGesture;
  if (!g || g.id !== e.pointerId) return;
  fgeDropGesture(g);
  fgeTouchSyncHold();
  if (g.mode === "tap" && g.held) {
    fgeTapKey(fgeGestureKey("longPress"));
  } else if (g.mode === "tap") {
    // WhyNot: 離した所で押さない — 指を離す時のずれで隣のボタンを押す。押した時の位置に戻してから押す。
    if (!fgeTouchSeen(g)) fgeTouchClick(g.px, g.py);
  } else if (g.mode === "swipe") {
    var dx = e.clientX - g.x0, dy = e.clientY - g.y0;
    // WhyNot: 画面の端から始まった払いをスワイプにしない — Android・iOS の「戻る」のジェスチャーと同じ指の動きで、両方が起きる。
    var fromEdge = g.x0 < fgeEdgeMargin || g.x0 > innerWidth - fgeEdgeMargin;
    if (!fromEdge && Math.abs(dx) >= fgeSwipeMin && Math.abs(dx) >= Math.abs(dy) * 1.5) {
      var key = fgeGestureKey(dx < 0 ? "swipeLeft" : "swipeRight");
      if (key) fgeTapKey(key);
    }
  } else if (g.mode === "scroll") {
    var sdx = e.clientX - g.x0, sdy = e.clientY - g.y0;
    // WhyNot: 上下の端から始まった払いを出さない — 通知の引き出しとホームへ戻る指の動きと同じで、両方が起きる。
    var fromEdgeY = g.y0 < fgeEdgeMargin || g.y0 > innerHeight - fgeEdgeMargin;
    if (!fromEdgeY && Math.abs(sdy) >= fgeSwipeMin && Math.abs(sdy) >= Math.abs(sdx) * 1.5) {
      var vkey = fgeGestureKey(sdy < 0 ? "swipeUp" : "swipeDown");
      if (vkey) fgeTapKey(vkey);
    }
  }
}
function fgeGestureCancel(e) {
  if (fgeExtraTaps.delete(e.pointerId)) { fgeTouchSyncHold(); return; }
  if (fgeGesture && fgeGesture.id === e.pointerId) { fgeDropGesture(fgeGesture); fgeTouchSyncHold(); }
}
// iOS の WebKit は pointerup・pointercancel を落とすことがある。touch の event の今触れている指に canvas の指が 1 本も無ければ、残った追い先を捨てる。
// WhyNot: すぐ捨てない — touchend が pointerup より先に来る端末で、離したタップが消える。
function fgeTouchPrune(e) {
  for (var i = 0; i < e.touches.length; i++) if (e.touches[i].target === fgeCanvas) return;
  if (!fgeGesture && fgeExtraTaps.size === 0) return;
  var g = fgeGesture, ids = Array.from(fgeExtraTaps.keys());
  setTimeout(function () {
    if (g && fgeGesture === g) fgeDropGesture(g);
    ids.forEach(function (id) { fgeExtraTaps.delete(id); });
    fgeTouchSyncHold();
  }, 100);
}

function fgeNotePointer(e) { fgePointer.touch = e.pointerType === "touch"; }

// WhyNot: 断られたら諦めない — ブラウザは操作の直後しか許さず、Esc で抜けた直後も断るので、次の操作で頼み直す。
var fgeMouseCapture = { wanted: false, asking: false, releasing: false };
function fgeRequestMouseCapture() {
  var c = fgeMouseCapture;
  if (!c.wanted || c.asking || document.pointerLockElement === fgeCanvas || !fgeCanvas.requestPointerLock) return;
  c.asking = true;
  var failed = function () { c.asking = false; };
  try {
    var asked = fgeCanvas.requestPointerLock();
    if (asked && asked.catch) asked.catch(failed);
  } catch (e) { failed(); }
}
function fgeSetMouseCaptured(on) {
  var c = fgeMouseCapture;
  c.wanted = on;
  // WhyNot: 最後の操作が指なら宣言の所で頼まない — 直前のタップの許しが残っていて Android の Chrome は lock を掛け、指が全部 canvas へ吸われて画面のパッドに届かない。
  if (on) { if (!fgePointer.touch) fgeRequestMouseCapture(); return; }
  if (document.pointerLockElement === fgeCanvas) { c.releasing = true; document.exitPointerLock(); }
}
// WhyNot: fgeWireMouseCapture に入れない — 押す前に描く最初のコマが lock を頼み、Promise を返さない版は失敗を pointerlockerror だけで知らせる。押した後に付けると asking が立ったままになり、以後の頼みが全部止まる。
function fgeWirePointerLockError() {
  document.addEventListener("pointerlockerror", function () { fgeMouseCapture.asking = false; });
}
function fgeWireMouseCapture() {
  document.addEventListener("pointerlockchange", function () {
    var c = fgeMouseCapture;
    c.asking = false;
    var locked = document.pointerLockElement === fgeCanvas;
    // WhyNot: 頼んだ後に宣言が変わった lock を残さない — 返事を待つ間に放すと、lock だけが後から掛かる。
    if (locked && !c.wanted) { c.releasing = true; document.exitPointerLock(); return; }
    // WhyNot: フォーカスが外れた解除を Esc にしない — 窓を切り替えただけでゲームのメニューが開く。戻って次の操作で掛け直す。
    if (!locked && c.wanted && !c.releasing && document.hasFocus() && document.visibilityState === "visible") fgeLatch.Escape = true;
    if (!locked) c.releasing = false;
  });
  // WhyNot: mousedown で頼まない — Android の Chrome は指のタップにも互換の mousedown を出し、lock が掛かると指が全部 canvas へ吸われて画面のパッドに届かない。
  window.addEventListener("pointerdown", function (e) { if (e.pointerType === "mouse") fgeRequestMouseCapture(); });
  // WhyNot: Esc で頼み直さない — Esc で放した状態の Esc（メニューの閉じる）で、また掛かる。
  window.addEventListener("keydown", function (e) { if (e.code !== "Escape") fgeRequestMouseCapture(); });
}

function fgeWireInput() {
  window.addEventListener("keydown", function (e) {
    if (fgeSwallow[e.code]) e.preventDefault();
    fgeKeys[e.code] = true;
    if (!e.repeat) fgeLatch[e.code] = true;
    fgeApplyFullscreen();
    fgeAudio.wake();
  });
  window.addEventListener("keyup", function (e) { fgeKeys[e.code] = false; });
  window.addEventListener("blur", function () { fgeReleaseAll(); fgePadReleaseAll(); fgeTouchForget(); });
  window.addEventListener("focus", fgeReleaseAll);
  document.addEventListener("visibilitychange", function () {
    if (document.hidden) { fgeReleaseAll(); fgePadReleaseAll(); fgeTouchForget(); }
    fgeAudio.onVisibility();
  });
  var scale = function () {
    var rect = fgeCanvas.getBoundingClientRect();
    return { rect: rect, sx: fgeCanvas.width / Math.max(1, rect.width), sy: fgeCanvas.height / Math.max(1, rect.height) };
  };
  var toCanvas = function (e) {
    var s = scale();
    return { x: (e.clientX - s.rect.left) * s.sx, y: (e.clientY - s.rect.top) * s.sy, s: s };
  };
  var place = function (e) {
    var p = toCanvas(e);
    fgePointer.x = p.x;
    fgePointer.y = p.y;
    return p;
  };
  fgeCanvas.addEventListener("pointermove", function (e) {
    if (e.pointerType !== "touch") fgeNotePointer(e);
    if (e.pointerType === "touch") { fgeGestureMove(e, toCanvas(e)); return; }
    var p = place(e);
    // WhyNot: 位置の差で動きを出さない — 初めの 1 回と、canvas の外から戻った時に跳ぶ。
    if (document.hasFocus()) { fgePointer.dx += (e.movementX || 0) * p.s.sx; fgePointer.dy += (e.movementY || 0) * p.s.sy; }
  });
  fgeCanvas.addEventListener("pointerenter", function (e) { if (e.pointerType !== "touch") place(e); });
  fgeCanvas.addEventListener("pointerdown", function (e) {
    fgeNotePointer(e);
    if (e.pointerType === "touch") {
      // WhyNot: 指は押した時にクリックにしない — 縦に払う（バックログ）・長押しと見分けられない。離した時に決める。
      // WhyNot: 暗黙の capture を当てにしない — iOS の WebKit は capture の外の move を届けない。
      try { fgeCanvas.setPointerCapture(e.pointerId); } catch (err) { /* 押し終えた指 */ }
      fgeGestureDown(e, toCanvas(e));
      return;
    }
    place(e);
    if (e.button >= 0 && e.button < 3) { fgePointer.buttons[e.button] = true; fgePointer.latch[e.button] = true; }
    fgeApplyFullscreen();
  });
  window.addEventListener("pointerup", function (e) {
    fgeApplyFullscreen();
    fgeAudio.wake();
    if (e.pointerType === "touch") { fgeGestureUp(e); return; }
    if (e.button >= 0 && e.button < 3) fgePointer.buttons[e.button] = false;
  });
  window.addEventListener("pointercancel", function (e) { if (e.pointerType === "touch") fgeGestureCancel(e); });
  window.addEventListener("touchend", fgeTouchPrune, { passive: true });
  window.addEventListener("touchcancel", fgeTouchPrune, { passive: true });
  fgeCanvas.addEventListener("wheel", function (e) {
    e.preventDefault();
    var unit = e.deltaMode === 1 ? 1 : e.deltaMode === 2 ? 3 : 1 / 100;
    fgePointer.wheel -= e.deltaY * unit;
  }, { passive: false });
  // 長押しのメニュー・2 本指の拡大（iOS は user-scalable=no を無視する）・ダブルタップの拡大を止める。
  // WhyNot: エラー表示の中は止めない — 右クリックでコピーできなくなる。
  document.addEventListener("contextmenu", function (e) { if (!(e.target.closest && e.target.closest("#fge-error"))) e.preventDefault(); });
  document.addEventListener("gesturestart", function (e) { e.preventDefault(); });
  document.addEventListener("dblclick", function (e) { e.preventDefault(); });
}

// ── 使った素材の記録（頁の旗 usedAssets。書き出しが後回しの候補を出すのに window.fgeUsedAssets を読む）──
// 形は go/exportweb_titleassets.go の webUsedAssets。
// WhyNot: 読んだファイルは early に入れない — 後回しの物を読みに来るのは、届いたかを見てから読む裏の読み込み（BackgroundLoad）で、届く前の読みは「無い」で返るだけ。
var fgeUsedAssets = fgeSwitches.usedAssets ? { frame: 0, texture: {}, sound: {}, file: {}, early: {} } : null;
window.fgeUsedAssets = fgeUsedAssets;
function fgeNoteUsed(kind, joined) {
  if (fgeNet4g && kind !== "file") fgeNoteMissingSkips(kind, joined);
  if (fgeUsedAssets === null) return;
  var seen = fgeUsedAssets[kind];
  var early = fgeUsedAssets.early;
  String(joined).split("\n").forEach(function (raw) {
    var name = kind === "file" ? fgeNormPath(raw) : raw;
    if (name.length === 0) return;
    if (!(name in seen)) seen[name] = fgeUsedAssets.frame;
    if (kind === "file" || name in early) return;
    var e = fgeDeferred.byName.get(name);
    if (e && !fgeDeferredArrived(e)) early[name] = fgeUsedAssets.frame;
  });
}

// ── 頁の旗 net:4g（?fge=4g）: 後回しの 1 本ずつを、書き出しが見積もった 4G で届く秒（bundle.json の arrivalSeconds）まで渡さない ──
// 秒は押した時から数える（開いてすぐ押した人が一番待つ形）。撮る頁（旗 capture）は main を呼ぶ時から。
// WhyNot: 頁の fetch を遅らせて回線をまねない — 手元のサーバーは速すぎ、Chrome の回線の絞りは Service Worker の取り物に掛からない。届いたと見せる時刻だけを見積もりに合わせる。
var fgeNet4g = fgeSwitches.net === "4g";
var fgeNetClock = { at: -1, waiters: [] };
function fgeNetStartClock() {
  if (fgeNetClock.at >= 0) return;
  fgeNetClock.at = performance.now();
  fgeNetClock.waiters.splice(0).forEach(function (f) { f(); });
}
function fgeNetGate(e) {
  if (!fgeNet4g || !(e.arrivalSeconds > 0)) return null;
  return new Promise(function (resolve) {
    var wait = function () { setTimeout(resolve, Math.max(0, fgeNetClock.at + e.arrivalSeconds * 1000 - performance.now())); };
    if (fgeNetClock.at >= 0) wait(); else fgeNetClock.waiters.push(wait);
  });
}
// window.fgeMissingWaits: engine の待ちごとに { reason, kind（pressed = 押した所へ戻して待った・stopped = 前の World のまま止まった）, names, firstFrame, frames, seconds }。
// window.fgeMissingSkips: 届く前に描かずに・鳴らさずに進んだ名前ごとに { name, kind（texture・sound）, why（placeholder・skip・gaveUp）, frame }（旗 net:4g の頁だけ）。
// WhyNot: 待ちの記録を際限なく積まない — 長く遊ぶ頁で、控えの外の待ちを繰り返すと配列が育ち続ける。
var fgeMissingLimit = 200;
window.fgeMissingWaits = [];
window.fgeMissingSkips = [];
var fgeMissingWaitOpen = null;
var fgeMissingSkipSeen = new Set();
function fgeNoteMissingWait(lw) {
  var cur = fgeMissingWaitOpen;
  var kind = lw === null ? "" : lw.pressed ? "pressed" : "stopped";
  if (cur !== null && (lw === null || cur.kind !== kind || cur.reason !== lw.reason)) {
    cur.frames = fgeFrameNo - cur.firstFrame;
    cur.seconds = Math.round(performance.now() - cur.startedAt) / 1000;
    fgeMissingWaitOpen = cur = null;
  }
  if (lw === null) return;
  if (cur === null) {
    if (window.fgeMissingWaits.length >= fgeMissingLimit) return;
    cur = fgeMissingWaitOpen = { reason: lw.reason, kind: kind, names: [], firstFrame: fgeFrameNo, frames: 0, seconds: 0, startedAt: performance.now() };
    window.fgeMissingWaits.push(cur);
  }
  lw.names.forEach(function (n) { if (cur.names.indexOf(n) < 0) cur.names.push(n); });
  cur.frames = fgeFrameNo - cur.firstFrame;
}
function fgeNoteMissingSkips(kind, joined) {
  String(joined).split("\n").forEach(function (name) {
    if (name.length === 0 || fgeMissingSkipSeen.has(name)) return;
    var e = fgeDeferred.byName.get(name);
    if (!e || fgeDeferredArrived(e)) return;
    fgeMissingSkipSeen.add(name);
    if (window.fgeMissingSkips.length >= fgeMissingLimit) return;
    var onMissing = fgeDeferredPolicy(name).split("\n")[0];
    var waits = onMissing === "wait" || (onMissing === "" && kind === "texture");
    window.fgeMissingSkips.push({ name: name, kind: kind, why: waits ? "gaveUp" : onMissing || "skip", frame: fgeFrameNo });
  });
}

// ── 素材の表 ──
var fgeAssets = new Map();
var fgeDecoder = new TextDecoder("utf-8");
function fgeNormPath(path) {
  var p = String(path).replace(/\\/g, "/");
  while (p.startsWith("./")) p = p.slice(2);
  return p;
}
function fgeAssetHas(path) { return fgeAssets.has(fgeNormPath(path)); }
function fgeAssetText(path) {
  fgeNoteUsed("file", fgeNormPath(path));
  var b = fgeAssets.get(fgeNormPath(path));
  return b === undefined ? null : fgeDecoder.decode(b);
}
function fgeAssetBytes(path) {
  fgeNoteUsed("file", fgeNormPath(path));
  var b = fgeAssets.get(fgeNormPath(path));
  return b === undefined ? null : new Int8Array(b.buffer, b.byteOffset, b.byteLength);
}

// ── 画像（createImageBitmap で解いた物）──
var fgeImages = new Map();
function fgeTexImageBitmap(path, alpha) {
  var bmp = fgeImages.get(path);
  if (!bmp) {
    console.warn("[fge] 絵 " + path + " の ImageBitmap が無い — 上げない");
    return false;
  }
  fgeGl.pixelStorei(fgeGl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
  if (alpha) fgeGl.texImage2D(fgeGl.TEXTURE_2D, 0, fgeGl.RGBA8, fgeGl.RGBA, fgeGl.UNSIGNED_BYTE, bmp);
  else fgeGl.texImage2D(fgeGl.TEXTURE_2D, 0, fgeGl.RGB8, fgeGl.RGB, fgeGl.UNSIGNED_BYTE, bmp);
  return true;
}

// 版は道の後ろの最後の @ から。
function fgePlatformKey(path) { var n = fgeNormPath(path); return (fgeImageContentId(n) || n) + "@" + fgeVersion; }

// glb の中の絵の id（"<glb の道>@<版>#image<k>"）を、書き出しが bundle.json に書いた内容の id（glbImages）へ引く。
// 表に無い（実行時に増えた glb・衝突で外された絵）は null = 道の id のまま。
// WhyNot: 頁でバイトのハッシュを取らない — 同期で返す必要があり（wasm が同じ絵を二重に解く）、重複の判定は書き出しで済ませられる。
var fgeGlbImageIds = new Map();
function fgeImageContentId(id) {
  if (fgeGlbImageIds.size === 0) return null;
  var at = id.lastIndexOf("#image");
  if (at < 0) return null;
  var k = Number(id.slice(at + 6));
  var base = id.slice(0, at);
  var tail = "@" + fgeVersion;
  if (base.length >= tail.length && base.endsWith(tail)) base = base.slice(0, base.length - tail.length);
  var ids = fgeGlbImageIds.get(base);
  var c = ids && ids[k];
  return c ? "fgeimg:" + c : null;
}
// 同じ内容の id の絵の解き中（内容の id → Promise<null | 誤り>）。
var fgeImagePending = new Map();
// 解いた bitmap を id の絵として持つ。同じ内容の id を持っていれば bitmap は捨てて、その絵の別名を張る。
function fgeAdoptImage(id, bitmap) {
  var c = fgeImageContentId(id) || id;
  var held = fgeImages.get(c);
  if (held) bitmap.close(); else { fgeImages.set(c, bitmap); held = bitmap; }
  fgeImages.set(id, held);
}
// 内容の id c の絵を解いて id の絵にする（解き中は 1 本だけ）。誤りは Promise の値で返す（成功は null）。
function fgeDecodeImagePart(id, c, part) {
  var pr = createImageBitmap(new Blob([part], { type: fgeImageTypeOfBytes(part) }), { premultiplyAlpha: "none", colorSpaceConversion: "none" })
    .then(function (bitmap) { fgeAdoptImage(id, bitmap); return null; }, function (e) { return e || new Error("解けない"); })
    .then(function (err) { if (fgeImagePending.get(c) === pr) fgeImagePending.delete(c); return err; });
  fgeImagePending.set(c, pr);
  return pr;
}
function fgeTexImagePlatform(key) { return fgeTexImageBitmap(key.slice(0, key.lastIndexOf("@")), true); }
// WhyNot: 読み直しを「無い」にしない — 2 つの部屋が同じ jpg を貼ると、後の部屋の読み込みが道を読めずに落ちる。空のバイトでも platformImage が持っている絵を使う。
var fgeHeldImages = new Set();
var fgeEmptyBytes = new Uint8Array(0);
// done は必ず後から 1 回呼ぶ。
// WhyNot: ImageBitmap にした後も後回しの道の生のバイトを持たない — iOS Safari の 1 タブのメモリに、同じ絵が解いた物と二重に載る。
// WhyNot: 後回しでない道のバイトは空にしない — 起動の素材はゲームが何度でも読む前提で書かれている。
function fgeHoldImage(path, done) {
  var p = fgeNormPath(path);
  fgeNoteUsed("file", p);
  var bytes = fgeAssets.get(p);
  var label = "[loadtime] hold " + p;
  if (fgeDecodeTimes !== null) console.time(label);
  var finish = function () { if (fgeDecodeTimes !== null) console.timeEnd(label); done(); };
  createImageBitmap(new Blob([bytes], { type: fgeImageTypeOfBytes(bytes) }), { premultiplyAlpha: "none", colorSpaceConversion: "none" }).then(function (bitmap) {
    fgeImages.set(p, bitmap);
    if (fgeIsDeferredPath(p)) {
      fgeHeldImages.add(p);
      fgeAssets.set(p, fgeEmptyBytes);
    }
    finish();
  }, function (e) { console.warn("[fge] 絵 " + p + " を解けない: " + (e && e.message || e)); finish(); });
}

// バイト bytes（glb の中の絵）を ImageBitmap に解いて id の道で持つ（fgeHoldImage のバイトの版）。done は必ず後から 1 回呼ぶ。
// WhyNot: 解いた画素を wasm へ読み戻さない — 読み戻しと 3 回の写しと SHA-256 が、束が届いたコマに乗る。描き手は道の絵と同じく ImageBitmap から GPU へ上げる。
function fgeHoldImageBytes(id, bytes, done) {
  var p = fgeNormPath(id);
  var label = "[loadtime] hold " + p + "（" + bytes.length + " バイト）";
  if (fgeDecodeTimes !== null) console.time(label);
  var finish = function () { if (fgeDecodeTimes !== null) console.timeEnd(label); done(); };
  var c = fgeImageContentId(p) || p;
  var decode = function () {
    fgeDecodeImagePart(p, c, bytes).then(function (err) {
      if (err) console.warn("[fge] 絵 " + p + " を解けない: " + (err && err.message || err));
      finish();
    });
  };
  // WhyNot: done を同期で呼ばない — 呼び手は「後から 1 回」を前提にしている。
  var held = function () { fgeImages.set(p, fgeImages.get(c)); Promise.resolve().then(finish); };
  if (fgeImages.has(c)) held();
  else if (fgeImagePending.has(c)) fgeImagePending.get(c).then(function () { if (fgeImages.has(c)) held(); else decode(); });
  else decode();
}

// 届いた glb（path・bytes）の中の絵を、届いた時に ImageBitmap へ解いておく（id は Gltf.fromGlbTexturedKeyedUsingOptions が
// versionedKey の key で作る "<fgePlatformKey(path)>#image<番号>"）。待たない。解けない絵は飛ばす（wasm が読む時に解く）。
// WhyNot: wasm が読む時まで待たない — 絵 1 枚ごとに createImageBitmap を待つ間ゲームのループが止まり、束が届いたコマに絵の枚数だけ乗る。
function fgePreholdGlbImages(path, bytes) {
  if (!/\.glb$/i.test(path) || !bytes || bytes.length < 20) return;
  try {
    var view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    if (view.getUint32(0, true) !== 0x46546C67) return;
    var jsonLength = view.getUint32(12, true);
    var json = JSON.parse(new TextDecoder().decode(bytes.subarray(20, 20 + jsonLength)));
    var binStart = 20 + jsonLength + 8;
    var key = fgePlatformKey(path);
    (json.images || []).forEach(function (image, k) {
      var bv = image.bufferView === undefined ? null : (json.bufferViews || [])[image.bufferView];
      if (!bv) return;
      var start = binStart + (bv.byteOffset || 0);
      var part = bytes.subarray(start, start + bv.byteLength);
      var id = fgeNormPath(key + "#image" + k);
      if (fgeImages.has(id)) return;
      var c = fgeImageContentId(id) || id;
      if (fgeImages.has(c)) { fgeImages.set(id, fgeImages.get(c)); return; }
      if (fgeImagePending.has(c)) {
        fgeImagePending.get(c).then(function () { if (!fgeImages.has(id) && fgeImages.has(c)) fgeImages.set(id, fgeImages.get(c)); });
        return;
      }
      // 解けない絵は wasm が読む時に解き直して知らせる
      fgeDecodeImagePart(id, c, part);
    });
  } catch (e) { /* 壊れた glb は wasm が読む時に知らせる */ }
}

// ── 音 ──
var fgeAudio = {
  ctx: null, master: null, monitor: null, monitorGain: 1, sounds: new Map(), manifestSeconds: new Map(), wasRunning: false, started: false,
  setMonitorGain: function (v) {
    var g = typeof v === "number" && isFinite(v) ? Math.max(0, Math.min(4, v)) : 1;
    this.monitorGain = g;
    if (this.monitor && this.ctx) {
      try {
        this.monitor.gain.setTargetAtTime(g, this.ctx.currentTime, 0.015);
      } catch (e) {
        this.monitor.gain.value = g;
      }
    }
  },
  has: function (name) { return this.sounds.has(name); },
  play: function (name) {
    var s = this.sounds.get(name);
    if (!s || !this.ctx) return;
    if (fgeDecodeTimes !== null && fgeDeferred.byName.has(name)) console.log("[loadtime] 後回しの音 " + name + " を鳴らす at " + performance.now().toFixed(0) + " ms");
    this.stop(name);
    var src = this.ctx.createBufferSource();
    src.buffer = s.buffer;
    src.loop = s.loop;
    // 頭から 1 回鳴らした後は [loopStart, loopEnd) を回す（デスクトップの smpl のループ点と同じ回り方）。
    if (s.loopEnd > 0) { src.loopStart = s.loopStart; src.loopEnd = s.loopEnd; }
    src.playbackRate.value = s.pitch;
    src.connect(s.gain);
    src.onended = function () { if (s.source === src) s.source = null; };
    s.source = src;
    src.start();
  },
  stop: function (name) {
    var s = this.sounds.get(name);
    if (!s || !s.source) return;
    var src = s.source;
    s.source = null;
    try { src.stop(); } catch (e) { /* 鳴り終えた物 */ }
  },
  setVolume: function (name, v) { var s = this.sounds.get(name); if (s) s.gain.gain.value = Math.max(0, v); },
  setPitch: function (name, p) {
    var s = this.sounds.get(name);
    if (!s) return;
    s.pitch = Math.max(0.01, p);
    if (s.source) s.source.playbackRate.value = s.pitch;
  },
  setLooping: function (name, loop) {
    var s = this.sounds.get(name);
    if (!s) return;
    s.loop = !!loop;
    if (s.source) s.source.loop = s.loop;
  },
  isLooping: function (name) { var s = this.sounds.get(name); return !!(s && s.loop); },
  setMaster: function (g) { if (this.master) this.master.gain.value = Math.max(0, Math.min(1, g)); },
  // WhyNot: 届く前（後回し・解けなかった音）に 0 を返さない — 描く元を組む時（押した直後）に長さを読むゲームが、待つ秒を失う。元の長さは書き出しが bundle.json に書いてある。
  seconds: function (name) { var s = this.sounds.get(name); return s ? s.buffer.duration : (this.manifestSeconds.get(name) || 0); },
  // WhyNot: タブが裏の間も鳴らし続けない — ゲームのループは止まるのに、ループの曲だけ先へ進む。
  onVisibility: function () {
    if (!this.ctx) return;
    if (document.hidden) { this.wasRunning = this.ctx.state === "running"; this.ctx.suspend(); }
    else if (this.wasRunning) this.ctx.resume();
  },
  // 始めた後に止まっていたら（断られた・電話などで iOS が止めた）、次の操作の中で起こし直す。
  wake: function () {
    if (this.ctx && this.started && !document.hidden && this.ctx.state !== "running") this.ctx.resume();
  }
};

// 埋め込み先の親ウィンドウからのモニター音量指定（ゲーム本体の master とは別段の GainNode に掛ける）。
window.addEventListener("message", function (e) {
  if (!window.parent || window.parent === window || e.source !== window.parent) return;
  var d = e.data;
  if (!d || typeof d !== "object" || d.type !== "fge:monitor-audio") return;
  fgeAudio.setMonitorGain(d.muted ? 0 : Number(d.gain));
});

// ── 1 コマの CPU と、描き替えから wasm が戻るまでの遅れの控え ──
function fgeRing(size) {
  return {
    values: new Float64Array(size), count: 0,
    push: function (v) { this.values[this.count % this.values.length] = v; this.count++; },
    summary: function () {
      var n = Math.min(this.count, this.values.length);
      if (n === 0) return { frames: 0 };
      var s = Array.prototype.slice.call(this.values, 0, n).sort(function (a, b) { return a - b; });
      var at = function (q) { return s[Math.min(n - 1, Math.floor(q * n))]; };
      var sum = s.reduce(function (a, b) { return a + b; }, 0);
      return { frames: n, mean: +(sum / n).toFixed(3), median: +at(0.5).toFixed(3), p95: +at(0.95).toFixed(3), max: +s[n - 1].toFixed(3) };
    },
    // 通し番号 from 以降に入れた値の最大（輪に残っている分だけ）。
    maxSince: function (from) {
      var lo = Math.max(from, this.count - this.values.length), m = -1;
      for (var i = lo; i < this.count; i++) m = Math.max(m, this.values[i % this.values.length]);
      return m < 0 ? null : +m.toFixed(1);
    },
    reset: function () { this.count = 0; }
  };
}
var fgeStats = {
  cpuRing: fgeRing(600), lagRing: fgeRing(600),
  cpu: function (ms) { this.cpuRing.push(ms); },
  lag: function (ms) { this.lagRing.push(ms); },
  summary: function () { return { cpu: this.cpuRing.summary(), lag: this.lagRing.summary() }; },
  reset: function () { this.cpuRing.reset(); this.lagRing.reset(); }
};

// ── 起動画面（デスクトップの Splash.flix と同じ配置・色・ゲージ・字）──
// 押す前も押した後（wasm の LoadProgress）も、ここが #fge-splash の canvas に描く 1 枚の絵を出し続ける。
// 寸法の式は engine/src/render2d/Splash.flix の drawables と同じ（design の座標で組み、描き先へ黒帯ありで広げる）。
// WhyNot: 押す前の画面を HTML の字とバーで組まない — 押した後の wasm の起動画面とデスクトップがドットの字で描くので、同じ絵に見えない。
var fgeSplash = {
  data: null, bundle: null, design: { w: 0, h: 0 }, phase: "", ratio: null, ready: false, tapped: false,
  font: null, logo: null, glyphs: null, tints: {}, canvas: null, ctx: null,
  startedAt: performance.now(), drawn: "", running: false, layout: null
};
var fgeSplashColors = { backdrop: "#0b0e12", white: "#ffffff", brand: "rgb(158,204,242)", dim: "rgb(140,148,163)" };
function fgeProgress(phase, done, total) {
  fgeSplash.phase = phase;
  fgeSplash.ratio = total > 0 ? Math.max(0, Math.min(1, done / total)) : null;
}
// wasm（LoadProgress）が起動の進みを知らせる口。押す前に main を回す頁では、押すまで画面の字とゲージを書き替えず、控えに置く（押した時に出す）。
// WhyNot: 押す前も画面を進めない — 人は押すかどうかを決めるだけで、main の長い task の間は動くゲージが止まって見え、「タッチして開始」の下で嘘になる。
function fgeProgressFromGame(phase, done, total) {
  if (fgeTapState.holding) { fgeTapState.held = [phase, done, total]; return; }
  fgeProgress(phase, done, total);
}
function fgeSplashInit(bundle) {
  var data = bundle.splash || {};
  fgeSplash.data = data;
  fgeSplash.bundle = bundle;
  fgeSplash.design = fgeSplashDesign(bundle, data);
  var prompt = document.getElementById("fge-prompt");
  if (prompt) prompt.textContent = data.startPrompt || "Tap to start";
  if (data.glyphs) {
    fgeSplash.glyphs = new Map();
    for (var i = 0; i + 14 <= data.glyphs.length; i += 14) {
      var hex = function (at, n) { return parseInt(data.glyphs.substr(i + at, n), 16) || 0; };
      fgeSplash.glyphs.set(hex(0, 4), { x: hex(4, 3), y: hex(7, 3), w: hex(10, 2), adv: hex(12, 2) });
    }
  }
  var load = function (url, key) {
    if (!url) return;
    var img = new Image();
    img.onload = function () { fgeSplash[key] = img; fgeSplash.tints = {}; fgeSplash.drawn = ""; };
    img.src = url;
  };
  load(data.font, "font");
  load(data.logo, "logo");
  fgeSplashRun();
}
// 押した後に WebLayer が選ぶ design と同じ物（縦の design は web.portraitDesign と今の画面の比から ProjectLoader.portraitDesignOf と同じ式で）。
function fgeSplashDesign(bundle, data) {
  var spec = data.portraitDesign;
  if (spec && fgeWantsPortrait() && innerWidth > 0 && innerHeight > 0) {
    var h = Math.round(spec.width * innerHeight / innerWidth);
    return { w: spec.width, h: Math.min(spec.maxHeight, Math.max(spec.minHeight, h)) };
  }
  if (bundle.design && bundle.design.w > 0 && bundle.design.h > 0) return { w: bundle.design.w, h: bundle.design.h };
  return { w: Math.max(1, innerWidth), h: Math.max(1, innerHeight) };
}
function fgeSplashRun() {
  if (fgeSplash.running) return;
  fgeSplash.running = true;
  // WhyNot: main の最初のコマ（fgeStarted）で描くのをやめない — 押した後のロゴと、待ちのあるコマの間は起動の画面が出たまま残る。
  var tick = function () {
    if (!fgeSplash.running && !fgeAfterTap.showing && !fgeBootShown) return;
    if (fgeAfterTap.showing) fgeAfterTapStep(); else fgeSplashDraw();
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
}
// 後回しの素材の進み具合（配るバイトの割合）。後回しが無ければ null（2 本目の線を出さない）。
function fgeSplashDeferredRatio() {
  var all = 0, got = 0;
  fgeDeferred.entries.forEach(function (e) {
    all += e.bytes;
    if (e.state === "parsing" || e.state === "downloaded" || e.state === "loaded" || e.state === "released") got += e.bytes;
  });
  return all > 0 ? got / all : null;
}
function fgeSplashLayout(dw, dh) {
  var d = fgeSplash.data || {};
  var scale = Math.max(1, Math.floor(dh / 200));
  var logoBase = fgeSplash.logo ? fgeSplash.logo.naturalHeight : 0;
  var logoH = 0;
  if (logoBase > 0) {
    logoH = logoBase / 4;
    [logoBase / 4, logoBase / 2, logoBase, logoBase * 2].forEach(function (h) { if (h <= dh * 0.3) logoH = Math.max(logoH, h); });
  }
  var lineH = ((d.ascent || 9) + (d.descent || 2) + (d.lineGap || 0)) * scale;
  var gaugeH = Math.max(2, 3 * scale);
  var gap = 4 * scale;
  var blockH = logoH + gap + lineH + gap * 2 + gaugeH + gap + lineH;
  var top = Math.floor((dh - blockH) / 2);
  var cx = Math.floor(dw / 2);
  var titleTop = top + logoH + gap;
  var gaugeTop = titleTop + lineH + gap * 2;
  var gaugeW = Math.floor(Math.min(dw - 16 * scale, dw * 0.6));
  return { scale: scale, logoH: logoH, lineH: lineH, gaugeH: gaugeH, cx: cx, logoTop: top, titleTop: titleTop,
           gaugeTop: gaugeTop, gaugeW: gaugeW, gaugeLeft: Math.floor(cx - gaugeW / 2), phaseTop: gaugeTop + gaugeH + gap };
}
// 白い字のアトラスを 1 色に塗った写し（色ごとに 1 枚だけ作る）。
function fgeSplashTint(color) {
  var t = fgeSplash.tints[color];
  if (t) return t;
  var f = fgeSplash.font;
  t = document.createElement("canvas");
  t.width = f.naturalWidth; t.height = f.naturalHeight;
  var c = t.getContext("2d");
  c.drawImage(f, 0, 0);
  c.globalCompositeOperation = "source-in";
  c.fillStyle = color;
  c.fillRect(0, 0, t.width, t.height);
  fgeSplash.tints[color] = t;
  return t;
}
function fgeSplashText(ctx, text, L, top, color) {
  if (text) fgeSplashTextPartial(ctx, text, text.length, L, top, color);
}
// main の同期処理中は canvas を描き直せない。進捗が不明な間だけ合成側でゲージを動かす。
var fgeBusyBar = null;
function fgeHideBusyBar() {
  if (!fgeBusyBar) return;
  fgeBusyBar.remove();
  fgeBusyBar = null;
}
function fgeShowBusyBar(layout) {
  var boot = document.getElementById("fge-boot");
  if (!boot || !boot.animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return false;
  var L = layout.L, k = layout.k;
  if (!fgeBusyBar) {
    fgeBusyBar = document.createElement("div");
    fgeBusyBar.style.cssText = "position:absolute;background:white;pointer-events:none;will-change:transform";
    boot.appendChild(fgeBusyBar);
    fgeBusyBar.animate([{transform:"translateX(0)"}, {transform:"translateX(300%)"}],
      {duration:950, iterations:Infinity, direction:"alternate", easing:"ease-in-out"});
  }
  var style = fgeBusyBar.style;
  style.left = (layout.x + k * L.gaugeLeft) + "px";
  style.top = (layout.y + k * L.gaugeTop) + "px";
  style.width = (k * L.gaugeW / 4) + "px";
  style.height = (k * L.gaugeH) + "px";
  return true;
}
function fgeSplashDraw() {
  var canvas = fgeSplash.canvas || (fgeSplash.canvas = document.getElementById("fge-splash"));
  if (!canvas) return;
  var dpr = window.devicePixelRatio || 1;
  var cw = Math.max(1, Math.round(canvas.clientWidth * dpr)), ch = Math.max(1, Math.round(canvas.clientHeight * dpr));
  // WhyNot: 押した後に design を測り直さない — 押した後の design は WebLayer が main で 1 回だけ決め、その後は回しても変えない。
  if (!fgeSplash.tapped && fgeSplash.bundle) fgeSplash.design = fgeSplashDesign(fgeSplash.bundle, fgeSplash.data);
  var dw = fgeSplash.design.w, dh = fgeSplash.design.h;

  var sub = fgeSplashDeferredRatio();
  var key = [cw, ch, dw, dh, fgeSplash.phase, fgeSplash.ratio, sub, !!fgeSplash.font, !!fgeSplash.logo].join("|");
  if (key === fgeSplash.drawn) return;
  fgeSplash.drawn = key;
  var ctx = fgeSplashBegin(canvas, cw, ch, dw, dh, dpr);
  if (ctx === null) return;
  var L = fgeSplash.layout.L;
  if (fgeSplash.logo && L.logoH > 0) {
    var lw = L.logoH * fgeSplash.logo.naturalWidth / fgeSplash.logo.naturalHeight;
    ctx.drawImage(fgeSplash.logo, Math.floor(L.cx - lw / 2), L.logoTop, lw, L.logoH);
  }
  fgeSplashText(ctx, "Flix_GE", L, L.titleTop, fgeSplashColors.brand);
  ctx.globalAlpha = 0.18;
  ctx.fillStyle = fgeSplashColors.white;
  ctx.fillRect(L.gaugeLeft, L.gaugeTop, L.gaugeW, L.gaugeH);
  ctx.globalAlpha = 1;
  if (fgeSplash.ratio !== null) {
    fgeHideBusyBar();
    var fw = Math.floor(L.gaugeW * fgeSplash.ratio);
    if (fw >= 1) ctx.fillRect(L.gaugeLeft, L.gaugeTop, fw, L.gaugeH);
  } else if (!fgeShowBusyBar(fgeSplash.layout)) {
    var bw = Math.floor(L.gaugeW * 0.25);
    ctx.fillRect(L.gaugeLeft + Math.floor((L.gaugeW - bw) / 2), L.gaugeTop, bw, L.gaugeH);
  }
  // 2 本目の細い線: 後回しの素材。押すのを待たせる物ではないので、ゲージより細く薄く。
  if (sub !== null) {
    var sh = Math.max(1, Math.floor(L.gaugeH / 4));
    var sy = L.gaugeTop + L.gaugeH + sh;
    ctx.globalAlpha = 0.10;
    ctx.fillRect(L.gaugeLeft, sy, L.gaugeW, sh);
    ctx.globalAlpha = 0.75;
    ctx.fillStyle = fgeSplashColors.brand;
    ctx.fillRect(L.gaugeLeft, sy, Math.floor(L.gaugeW * sub), sh);
    ctx.globalAlpha = 1;
  }
  fgeSplashText(ctx, fgeSplash.phase, L, L.phaseTop, fgeSplashColors.dim);
  fgeSplashPlacePrompt();
}
// 地の色で塗り、design の座標で描けるように変換を置く（黒帯の付け方は RenderFrame.calcViewport と同じ・design の比のまま描き先に収まる最大の枠）。
function fgeSplashBegin(canvas, cw, ch, dw, dh, dpr) {
  if (canvas.width !== cw || canvas.height !== ch) { canvas.width = cw; canvas.height = ch; }
  var ctx = fgeSplash.ctx || (fgeSplash.ctx = canvas.getContext("2d"));
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.globalAlpha = 1;
  ctx.fillStyle = fgeSplashColors.backdrop;
  ctx.fillRect(0, 0, cw, ch);
  if (dw <= 0 || dh <= 0) return null;
  var vpW, vpH;
  if (cw / ch > dw / dh) { vpH = ch; vpW = Math.trunc(ch * dw / dh); } else { vpW = cw; vpH = Math.trunc(cw * dh / dw); }
  var vpX = Math.floor((cw - vpW) / 2), vpY = Math.floor((ch - vpH) / 2), k = vpW / dw;
  ctx.setTransform(k, 0, 0, k, vpX, vpY);
  ctx.imageSmoothingEnabled = false;
  fgeSplash.layout = { L: fgeSplashLayout(dw, dh), k: k / dpr, x: vpX / dpr, y: vpY / dpr, dh: dh };
  return ctx;
}

// ── 押した後のロゴ（bundle.json の splash.afterTap）──
// 待つ物（afterTap.waitFor の group と後から取るコード）が残る時だけ、押した直後に出す。最短 minSeconds・待つ物が届けば切り上げ・上限 maxSeconds・
// 押すかキーで飛ばせる（押した拍から 0.3 秒は数えない）。この版で 1 度出したら（飛ばしても）localStorage に残し、2 回目からは出さない。
// 出している間は engine が World を進めない（fgeIsSplashShowing）。
// WhyNot: engine の View でロゴを描かない — main の起動が終わるまで描けず、押した後の起動と重ねられない。
// WhyNot: 待つ物が残っていても、届くまでの見込みが minSeconds より短い時は出さない — 出すと最短の秒だけ押した後の待ちが延びる。
var fgeAfterTap = { showing: false, startedAt: 0, skip: false, off: null, logo: null, sweep: null };
function fgeIsSplashShowing() { return fgeAfterTap.showing; }
function fgeAfterTapConfig() { return fgeSplash.data && fgeSplash.data.afterTap || null; }
function fgeAfterTapSeenKey() { return "fge-after-tap:" + fgeGameId + ":" + fgeVersion; }
// WhyNot: localStorage を読めない頁（sandbox の iframe）を「出した」扱いにしない — 決まりどおり、待つ物が残る時だけ出す。
function fgeAfterTapSeen() {
  try { return window.localStorage.getItem(fgeAfterTapSeenKey()) === "1"; } catch (e) { return false; }
}
function fgeAfterTapMarkSeen() {
  try { window.localStorage.setItem(fgeAfterTapSeenKey(), "1"); } catch (e) { /* 持てない頁は次も待つ物が残る時だけ出す */ }
}
// WhyNot: fgeDeferredArrived（絵は上げ終えて loaded）で切らない — main が動く前は誰も上げないので、ロゴが上限まで残る。バイトが手元に来たら切る。
// parsing（glb を Worker で解いている）もバイトは手元にあるので切る（数えないと Worker の起動と parse の分だけロゴが長く出る）。
function fgeAfterTapSettled(e) {
  return e.state === "parsing" || e.state === "downloaded" || e.state === "loaded" || e.state === "released" || (e.state === "failed" && e.permanent);
}
function fgeAfterTapPending(cfg) {
  var groups = cfg.waitFor || [];
  return fgeDeferred.entries.filter(function (e) { return e.group !== "" && groups.indexOf(e.group) >= 0 && !fgeAfterTapSettled(e); });
}
function fgeAfterTapCodeReady() { return fgeCode.state === "none" || fgeCode.state === "loaded"; }
// 待つ物がそろうまでの見込みの秒。旗 net:4g は書き出しの見積もり（押した時から数える）・ふつうは残りのバイトを今までの取る速さで割る。
// WhyNot: 速さを細かく測らない（Service Worker の取り物や取りかけの分も数える）— 外れても速く見積もる側、つまりロゴを出さない側（待たせない側）に倒れる。
function fgeAfterTapRemainingSeconds(cfg) {
  if (!fgeAfterTapCodeReady()) return Infinity;
  var pending = fgeAfterTapPending(cfg);
  if (pending.length === 0) return 0;
  if (fgeNet4g) return pending.reduce(function (a, e) { return Math.max(a, e.arrivalSeconds); }, 0);
  var bytes = pending.reduce(function (a, e) { return a + e.bytes; }, 0);
  var rate = fgeLoadLog.bytes / Math.max(0.001, performance.now() / 1000);
  return rate > 0 ? bytes / rate : Infinity;
}
function fgeAfterTapStart() {
  var cfg = fgeAfterTapConfig();
  if (cfg === null || cfg.mode === "none" || fgeCaptureFrame > 0 || fgeAfterTapSeen()) return;
  if (fgeAfterTapRemainingSeconds(cfg) < cfg.minSeconds) return;
  fgeHideBusyBar();
  fgeAfterTap.showing = true;
  fgeAfterTap.startedAt = performance.now();
  // ロゴの間の押しは捕捉の段で止め、ゲームの入力（fgeWireInput）へ渡さない（飛ばす押しが「はじめから」を決めないように）。keyup は止めない（押しっぱなしのキーが残らないように）。
  var events = ["keydown", "pointerdown", "mousedown", "touchstart", "click", "pointerup", "touchend"];
  var skip = function (e) {
    e.stopImmediatePropagation();
    if (e.type === "keydown" && e.repeat) return;
    if (e.type === "pointerup" && e.pointerType === "mouse") return;
    if (e.type === "pointerdown" || e.type === "mousedown" || e.type === "touchstart") return;
    if (performance.now() - fgeAfterTap.startedAt >= 300) fgeAfterTap.skip = true;
  };
  fgeAfterTap.off = function () { events.forEach(function (n) { window.removeEventListener(n, skip, true); }); };
  events.forEach(function (n) { window.addEventListener(n, skip, true); });
  if (cfg.mode === "custom" && cfg.logo) fgeAfterTap.logo = fgeImages.get(fgeNormPath(cfg.logo)) || null;
  fgeAfterTapSound(cfg);
}
function fgeAfterTapEnd() {
  fgeAfterTap.showing = false;
  if (fgeAfterTap.off) fgeAfterTap.off();
  fgeLatch = Object.create(null);
  fgePointer.latch = [false, false, false];
  fgeTapQueue = [];
  fgeAfterTapMarkSeen();
  fgeSplash.drawn = "";
  fgeSplashDraw();
  fgeFramePresented();
}
function fgeAfterTapStep() {
  var cfg = fgeAfterTapConfig();
  var t = (performance.now() - fgeAfterTap.startedAt) / 1000;
  var done = t >= cfg.minSeconds && fgeAfterTapCodeReady() && fgeAfterTapPending(cfg).length === 0;
  if (fgeAfterTap.skip || done || t >= cfg.maxSeconds) { fgeAfterTapEnd(); return; }
  fgeAfterTapDraw(t);
}
// 合成した短いジングル（3 つの音を上へ重ね、最後の音を 1 秒ほどで減らす）。custom の sound があればそれを 1 回鳴らす。
// WhyNot: engine のジングルを ogg で配らない — 起動の前に取る物が 1 本増える。WebAudio で作れば 0 バイト。
function fgeAfterTapSound(cfg) {
  var ctx = fgeAudio.ctx;
  if (!ctx || !fgeAudio.master) return;
  if (cfg.mode === "custom") {
    var bs = cfg.sound ? (fgeSplash.bundle.sounds || []).filter(function (s) { return fgeNormPath(s.path) === cfg.sound; })[0] : null;
    var got = bs ? fgeAudio.sounds.get(bs.name) : null;
    if (!got) return;
    var src = ctx.createBufferSource();
    src.buffer = got.buffer;
    src.connect(fgeAudio.master);
    src.start();
    return;
  }
  var t0 = ctx.currentTime + 0.05;
  [[523.25, 0.00], [659.25, 0.09], [783.99, 0.18], [1046.5, 0.30]].forEach(function (n, i) {
    var osc = ctx.createOscillator(), gain = ctx.createGain();
    var last = i === 3;
    osc.type = last ? "sine" : "triangle";
    osc.frequency.value = n[0];
    var at = t0 + n[1], peak = last ? 0.10 : 0.07, len = last ? 1.2 : 0.9;
    gain.gain.setValueAtTime(0, at);
    gain.gain.linearRampToValueAtTime(peak, at + 0.015);
    gain.gain.exponentialRampToValueAtTime(0.0005, at + len);
    osc.connect(gain);
    gain.connect(fgeAudio.master);
    osc.start(at);
    osc.stop(at + len + 0.05);
  });
}
function fgeEaseOut(x) { var c = Math.max(0, Math.min(1, x)); return 1 - (1 - c) * (1 - c) * (1 - c); }
// ロゴの上を斜めに横切る薄い光: 帯の中だけを残したロゴの写し（描く側が lighter で足すので、明るい線だけが光る）。
// WhyNot: 帯を白で塗って重ねない — ロゴの絵は暗い地まで不透明なので、地の四角ごと白く浮く。
function fgeAfterTapSweep(logo, w, h, s) {
  var sweep = fgeAfterTap.sweep;
  if (sweep === null || sweep.width !== w || sweep.height !== h) {
    sweep = fgeAfterTap.sweep = document.createElement("canvas");
    sweep.width = w; sweep.height = h;
  }
  var sc = sweep.getContext("2d");
  sc.globalCompositeOperation = "source-over";
  sc.clearRect(0, 0, w, h);
  sc.imageSmoothingEnabled = false;
  sc.drawImage(logo, 0, 0, w, h);
  sc.globalCompositeOperation = "destination-in";
  var band = w * 0.35, x = -band + (w + 2 * band) * s;
  var g = sc.createLinearGradient(x - band, 0, x + band, h);
  g.addColorStop(0, "rgba(255,255,255,0)");
  g.addColorStop(0.5, "rgba(255,255,255,0.8)");
  g.addColorStop(1, "rgba(255,255,255,0)");
  sc.fillStyle = g;
  sc.fillRect(0, 0, w, h);
  return sweep;
}
// ロゴが下から浮き上がり（0〜0.5 秒）、薄い光が斜めに横切り（0.45〜1.05 秒）、「Flix_GE」の字が 1 字ずつ出る（0.55 秒から）。
function fgeAfterTapDraw(t) {
  var canvas = fgeSplash.canvas || (fgeSplash.canvas = document.getElementById("fge-splash"));
  if (!canvas) return;
  var dpr = window.devicePixelRatio || 1;
  var cw = Math.max(1, Math.round(canvas.clientWidth * dpr)), ch = Math.max(1, Math.round(canvas.clientHeight * dpr));
  var ctx = fgeSplashBegin(canvas, cw, ch, fgeSplash.design.w, fgeSplash.design.h, dpr);
  if (ctx === null) return;
  var L = fgeSplash.layout.L;
  var logo = fgeAfterTap.logo || fgeSplash.logo;
  var rise = fgeEaseOut(t / 0.5);
  var lift = Math.round((1 - rise) * 12 * L.scale);
  // custom の絵は起動の時に解いた ImageBitmap（naturalWidth が無く width で読む）。
  var natW = logo ? logo.naturalWidth || logo.width : 0, natH = logo ? logo.naturalHeight || logo.height : 0;
  var logoH = natH <= 0 ? 0 : fgeAfterTap.logo ? Math.min(fgeSplash.design.h * 0.3, natH) : L.logoH;
  if (logoH > 0) {
    var lw = Math.max(1, Math.round(logoH * natW / natH)), lh = Math.max(1, Math.round(logoH));
    var lx = Math.floor(L.cx - lw / 2), ly = L.logoTop + lift;
    ctx.globalAlpha = rise;
    ctx.drawImage(logo, lx, ly, lw, lh);
    var s = (t - 0.45) / 0.6;
    if (s > 0 && s < 1) {
      ctx.globalCompositeOperation = "lighter";
      ctx.drawImage(fgeAfterTapSweep(logo, lw, lh, s), lx, ly);
      ctx.globalCompositeOperation = "source-over";
    }
  }
  ctx.globalAlpha = 1;
  if (fgeAfterTap.logo) return;
  var word = "Flix_GE";
  var shown = t < 0.55 ? 0 : Math.min(word.length, Math.floor((t - 0.55) / 0.06) + 1);
  if (shown > 0) fgeSplashTextPartial(ctx, word, shown, L, L.titleTop + lift, fgeSplashColors.brand);
}
// text の先頭 count 字だけを、全部を並べた時と同じ位置に描く（字が 1 つずつ出ても並びが動かない）。
function fgeSplashTextPartial(ctx, text, count, L, top, color) {
  if (!fgeSplash.font || !fgeSplash.glyphs) return;
  var cellH = (fgeSplash.data && fgeSplash.data.cellH) || 11;
  var width = 0;
  for (var i = 0; i < text.length; i++) { var g0 = fgeSplash.glyphs.get(text.charCodeAt(i)); if (g0) width += g0.adv; }
  var tint = fgeSplashTint(color);
  var pen = 0, x0 = L.cx - width * L.scale / 2;
  for (var j = 0; j < count; j++) {
    var g = fgeSplash.glyphs.get(text.charCodeAt(j));
    if (!g) continue;
    if (g.w > 0) ctx.drawImage(tint, g.x, g.y, g.w, cellH, x0 + pen * L.scale, top, g.w * L.scale, cellH * L.scale);
    pen += g.adv;
  }
}
// 「押して始める」の文言と指のアイコンを、一行の下の空きへ置く（CSS px）。
function fgeSplashPlacePrompt() {
  var el = document.getElementById("fge-start");
  var at = fgeSplash.layout;
  if (!el || !at) return;
  var L = at.L;
  var below = L.phaseTop + L.lineH;
  var y = at.y + (below + (at.dh - below) * 0.42) * at.k;
  var size = Math.max(15, Math.min(28, L.lineH * at.k * 0.55));
  el.style.top = y.toFixed(1) + "px";
  el.style.fontSize = size.toFixed(1) + "px";
}
// 起動の時刻（performance.now の ms）。書き出しの確かめ（押した後の速さの測り）が読む: readyAt「タッチして開始」が出た・
// tapAt 押した操作を受けた・tapEventAt その操作が起きた（event.timeStamp）・tapPaintAt 押した後の最初の rAF（波紋が描ける所）・firstFrameAt 最初のコマ。
// WhyNot: 押した後の最初の rAF を押した処理の頭の時刻で代えない — main は押した処理と同じタスクで走るので、波紋が画面に出るのは main が手を返した後になる。
// mainAt main を呼んだ・gateAt wasm が最初のコマを描き終えて、押されるのを待つ所（最初の present の前）に着いた・firstPresentAt 最初の present（絵が出た）・atTap 押した時点の起動の仕事の残り（fgeNoteAtTap）。
window.fgeBootTimes = { readyAt: -1, tapAt: -1, tapEventAt: -1, tapPaintAt: -1, firstFrameAt: -1, mainAt: -1, gateAt: -1, firstPresentAt: -1, atTap: null };
// 押す前に main を回す頁の状態。early: その道の頁か・holding: 押すまで起動画面の進みを控えに置く・held: その控え。
var fgeTapState = { early: false, holding: false, held: null };
// 押す前に main を呼ぶ頁か。呼ばない頁（撮る・?fge=tapfirst・縦の design・deferred:all）は今の順（押してから main）。
// WhyNot: 縦の design の頁を押す前に始めない — 向きを測るのは押した後の main で、押すまでに端末を回すと取り逃がす。deferred:all は後回しが届くまで main を待つ旗で、net:4g と重なると押す前の待ちが 60 秒で誤りになる。
function fgeStartsBeforeTap() {
  if (fgeCaptureFrame > 0 || fgeSwitches.tapfirst || fgeSwitches.deferred === "all") return false;
  return !(fgeSplash.data && fgeSplash.data.portraitDesign);
}
// wasm が、押されたかを問う（Browser.started と Browser.framePresented）。押す前に main を回さない頁はいつも真（1 回目の判定で抜け、手を返さない）。
// WhyNot: 待つ口に専用の @Async を足さない — AnimationFrame.waitFrame（既に @Async）を繰り返せば待てる。
function fgeTapReleased() {
  return !fgeTapState.early || fgeSplash.tapped;
}
// 最初のコマの計算と描きを終えて、押されるのを待つ所に着いた。測る側（web-startup の --tap waiting・telemetry の gateWaitMs）が読む。
function fgeGateReached() {
  if (window.fgeBootTimes.gateAt < 0) window.fgeBootTimes.gateAt = performance.now();
}
// 押した時点で残っていた起動の仕事の数（atTap）。起動の glb は Worker がまだ解いている数・後回しの glb は届いていない数が分かる。
function fgeNoteAtTap() {
  var boot = { total: fgeGlbBootEntries.length, parsed: 0, parsing: 0, queued: 0, fellBack: 0 };
  fgeGlbBootEntries.forEach(function (e) {
    if (e.state === "parsing") boot.parsing++; else if (e.state === "queued") boot.queued++; else boot.parsed++;
    if (e.fellBack) boot.fellBack++;
  });
  var glbs = fgeDeferred.entries.filter(function (e) { return e.file && !e.image && /\.glb$/i.test(e.path); });
  var arrived = glbs.filter(function (e) { return e.state === "downloaded" || e.state === "parsing" || e.state === "loaded" || e.state === "released"; }).length;
  window.fgeBootTimes.atTap = { gateReached: window.fgeBootTimes.gateAt >= 0, bootGlb: boot, deferredGlb: { total: glbs.length, arrived: arrived } };
}
function fgeSplashReady() {
  window.fgeBootTimes.readyAt = performance.now();
  fgeSplash.ready = true;
  fgeProgress("ready", 1, 1);
  fgeShow("fge-start", true);
  fgeSplash.drawn = "";
}
// 触った点からの波紋（Material のリップル）。キーの時は文言の真ん中から。そのまま起動画面のゲージへつなぐ。
function fgeSplashTapped(e) {
  fgeSplash.tapped = true;
  var boot = document.getElementById("fge-boot");
  var start = document.getElementById("fge-start");
  var x = innerWidth / 2, y = innerHeight / 2;
  var point = e && e.changedTouches && e.changedTouches[0] ? e.changedTouches[0] : e;
  if (point && typeof point.clientX === "number" && (point.clientX !== 0 || point.clientY !== 0)) { x = point.clientX; y = point.clientY; }
  else if (start) { var r = start.getBoundingClientRect(); x = r.left + r.width / 2; y = r.top + r.height / 2; }
  if (boot) {
    var radius = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
    var ripple = document.createElement("div");
    ripple.className = "fge-ripple";
    ripple.style.cssText = "left:" + (x - radius) + "px;top:" + (y - radius) + "px;width:" + (2 * radius) + "px;height:" + (2 * radius) + "px";
    ripple.addEventListener("animationend", function () { ripple.remove(); });
    boot.appendChild(ripple);
  }
  if (start) {
    start.classList.add("fge-leaving");
    setTimeout(function () { fgeShow("fge-start", false); }, 220);
  }
  fgeProgress("starting up...", 0, 0);
}
function fgeShow(id, on) { var el = document.getElementById(id); if (el) el.style.display = on ? "" : "none"; }
function fgeWireFpsOverlay() {
  if (!fgeSwitches.fps) return;
  var el = document.createElement("div");
  el.style.cssText = "position:fixed;left:8px;top:calc(8px + env(safe-area-inset-top,0px));z-index:9999;padding:4px 8px;font:14px/1.3 monospace;color:#fff;background:rgba(0,0,0,.65);pointer-events:none";
  document.body.appendChild(el);
  // WhyNot: 頼んだ描き手（fgeWantWebGpu）を出さない — WebGPU を頼んでも準備で落ちれば WebGL2 で描いている。文脈を取れたかで言う。
  var backend = window.fgeWebGpuTaken ? "webgpu" : "webgl2";
  // WhyNot: cpu の中央値だけを出さない — 止まりのコマは中央値に出ず、コンソールで fgeStats.summary() を打たないと見えない（直近 2 秒の最大も出す）。
  var frames = 0, since = performance.now(), marks = [];
  var tick = function (now) {
    frames++;
    if (now - since >= 500) {
      var ring = fgeStats.cpuRing, cpu = ring.summary();
      marks.push(ring.count);
      if (marks.length > 5) marks.shift();
      var peak = ring.maxSince(marks[0]);
      el.textContent = (frames * 1000 / (now - since)).toFixed(1) + " fps / cpu " + (cpu.frames ? cpu.median : "-") + " ms (max " + (peak === null ? "-" : peak) + ") / " + backend;
      frames = 0; since = now;
    }
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
}
// ── 後から取る wasm（分けた束の後から取る側）の状態。分けていない束はいつも none（engine は Loaded と読む）──
var fgeCode = { state: "none" };
window.fgeCode = fgeCode;
function fgeCodeState() { return fgeCode.state; }
// ── engine の待ち（App のループが届いていない物を待っている所）──
// window.fgeLoadWait = { reason, names, waited, progress, pressed } か null。
window.fgeLoadWait = null;
function fgeSetLoadWait(reason, joined, waited, progress, pressed) {
  if (reason === null) { window.fgeLoadWait = null; fgeNoteMissingWait(null); return; }
  var names = String(joined).split("\n").filter(function (n) { return n.length > 0; });
  window.fgeLoadWait = { reason: reason, names: names, waited: waited, progress: progress, pressed: pressed };
  fgeNoteMissingWait(window.fgeLoadWait);
  // P3 の記録: 待ちに出た名前は「タイトルの間に早く使った名前」（待つと描かれず fgeNoteUsed の early に乗らない）。
  if (fgeUsedAssets !== null) names.forEach(function (n) { if (!(n in fgeUsedAssets.early)) fgeUsedAssets.early[n] = fgeUsedAssets.frame; });
}
var fgeBootShown = true;
// WhyNot: 最初の pollEvents で起動の画面を外さない — 最初のコマから届いていない物を待つと、外した下に前の頁の色だけが出る。
// 起動の画面は 0.25 秒で薄れさせて外す（下から最初のコマが出る）。薄れる間に押した物は下のゲームへ通す。
function fgeFramePresented() {
  if (window.fgeBootTimes.firstPresentAt < 0) window.fgeBootTimes.firstPresentAt = performance.now();
  if (!fgeBootShown || fgeSplash.running || fgeAfterTap.showing || window.fgeLoadWait !== null) return;
  fgeBootShown = false;
  var boot = document.getElementById("fge-boot");
  if (!boot) return;
  boot.style.pointerEvents = "none";
  boot.style.transition = "opacity .25s ease-out";
  boot.style.opacity = "0";
  setTimeout(function () { fgeHideBusyBar(); fgeShow("fge-boot", false); }, 250);
}
function fgeStarted() {
  // 固定解像度のゲーム、録画、WebGPU では描画先を変えない。
  if (fgeCanvas.hasAttribute("data-adaptive-resolution") && fgeIsCoarse() &&
      fgeCaptureFrame <= 0 && !window.fgeWebGpuTaken && fgeGl) {
    fgeAdaptive = fgeResolutionController();
  }
  window.fgeBootTimes.firstFrameAt = performance.now();
  if (window.fgeBootTimes.gateAt < 0) window.fgeBootTimes.gateAt = window.fgeBootTimes.firstFrameAt;
  fgeSplash.running = false;
  fgeWireFpsOverlay();
  if (fgeDecodeTimes !== null) console.log("[loadtime] 最初のコマまで " + performance.now().toFixed(0) + " ms");
}
function fgeEnded() { fgeShow("fge-end", true); }
function fgeError(message) {
  var el = document.getElementById("fge-error");
  if (el) { el.textContent = message; el.style.display = ""; }
  // WhyNot: 押す前に main が落ちた頁に「タッチして開始」を残さない — 押しても何も起きない。
  if (fgeTapState.early && !fgeSplash.tapped && window.fgeBootTimes.mainAt >= 0) fgeShow("fge-start", false);
  console.error(message);
  fgeNameWasmFrames(message);
  // WhyNot: 撮る道具に待ち切らせない — 止まった頁は合図を出さないので、絵の遅れと見分けが付かないまま上限の秒数を待つ。
  if (fgeCaptureFrame > 0) window.fgeCaptureError = message;
}
window.addEventListener("error", function (e) {
  var err = e.error;
  fgeError("止まりました: " + (err && (err.message || String(err)) || e.message || e) + "（詳しくは開発者の道具の console）");
  if (err) fgeNameWasmFrames(err.stack);
});
window.addEventListener("unhandledrejection", function (e) { fgeError("止まりました: " + (e.reason && e.reason.stack || e.reason)); });

// ── 起動 ──
var fgeGameId = "game";
var fgeBundle = null;
// WhyNot: 取った物の記録を 250 本（ブラウザの既定）で止めない — 素材の多いゲームは起動の前に超え、Service Worker へ送る URL（fgeServiceWorkerReport）が欠ける。
try { performance.setResourceTimingBufferSize(4000); } catch (e) { /* 決められない版 */ }
// WhyNot: 素材と wasm を版なしの URL で取らない — 置き先のキャッシュで、古い wasm と新しい素材が混ざる。版は index.html が付けた ?v= を使う。
var fgeVersion = (function () {
  var src = document.currentScript ? document.currentScript.src : "";
  var m = /[?&]v=([^&]+)/.exec(src);
  return m ? m[1] : "";
})();
function fgeVersioned(path) { return fgeVersion ? path + "?v=" + fgeVersion : path; }
// WhyNot: 1 回で諦めない — スマホの回線では、大きな束を取る途中で通信が切れる（Failed to fetch）ことがあり、取り直せば通る。
// WhyNot: signal を止めた後は取り直さない — 止めるのは後回しの行列が取り直しへ回す時で、ここで取り直すと同じ道を 2 本取る。
async function fgeFetchBytes(path, signal) {
  var url = fgeVersioned(encodeURI(path));
  var last = null;
  for (var attempt = 0; attempt < 4; attempt++) {
    if (attempt > 0) await new Promise(function (r) { setTimeout(r, 500 * attempt * attempt); });
    if (signal && signal.aborted) throw new Error(path + " を取るのを止めた");
    try {
      var res = await fetch(url, signal ? { signal: signal } : undefined);
      if (res.ok) {
        var got = new Uint8Array(await res.arrayBuffer());
        fgeLoadLog.bytes += got.length;
        fgeLoadLog.count++;
        return got;
      }
      last = new Error(path + " を取れない（" + res.status + "）");
      last.status = res.status;
      if (res.status < 500) break;
    } catch (e) {
      if (signal && signal.aborted) throw e;
      last = new Error(path + " を取れない（" + e.message + "）");
    }
  }
  throw last;
}

// 書き出しが替えた配る道（WebP・Opus・gzip）。素材の表と画像の表には論理の道（project.json の道）で入れる。
var fgeTranscoded = {};
// 取ったバイトの和（旗 loadtime の「押すまでに取った量」。wasm は TeaVM の load が取るので入らない）。
var fgeLoadLog = { bytes: 0, count: 0, tapped: false };
function fgeServedPath(path) { return fgeTranscoded[path] || path; }
// WhyNot: .gz を名前だけで解かない — 置き先によっては Content-Encoding: gzip を付けて配り、fetch が既に解いた中身が届く。
async function fgeFetchAsset(path, signal) {
  var served = fgeServedPath(path);
  var bytes = await fgeFetchBytes("assets/" + served, signal);
  if (/\.fontatlas-webp$/.test(served)) return await fgeJoinAtlasPixels(served, bytes);
  if (!/\.gz$/.test(served) || bytes.length < 2 || bytes[0] !== 0x1f || bytes[1] !== 0x8b) return bytes;
  var stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}
// 画素だけを WebP にしたアトラス（go/exportweb_compress.go の webAtlasSuffix）を、元のアトラスのバイトに組み直す。
// 中身は「頭（52 バイト）・字の表（76 バイト × 字の数）・検算（16 バイト）」の後ろに、辺×辺の灰色の WebP。
// 組み直した物は RenderFontCache.decode が画素の検算（CRC32）で確かめるので、解き方の誤りは組み込みフォントへの切り替えとして出る。
// WhyNot: WebGL の readPixels で画素を取らない — 起動前で GL の文脈がまだ無い。2D の canvas は色空間の変換を切った ImageBitmap をそのまま写す。
async function fgeJoinAtlasPixels(served, bytes) {
  var view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (bytes.length < 52 || view.getUint32(0) !== 0x46474546 || view.getUint32(4) !== 0x4F4E5402) throw Object.assign(new Error(served + " はフォントアトラスの形でない"), { permanent: true });
  var side = view.getInt32(12);
  var tableEnd = 52 + view.getInt32(48) * 76;
  var restEnd = tableEnd + 16;
  if (side <= 0 || restEnd > bytes.length) throw Object.assign(new Error(served + " の頭の数が長さに合わない"), { permanent: true });
  var bitmap = await createImageBitmap(new Blob([bytes.subarray(restEnd)], { type: "image/webp" }),
    { premultiplyAlpha: "none", colorSpaceConversion: "none" });
  if (bitmap.width !== side || bitmap.height !== side) throw new Error(served + " の絵が " + bitmap.width + "x" + bitmap.height + "（頭は " + side + "）");
  var canvas = new OffscreenCanvas(side, side);
  var ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.drawImage(bitmap, 0, 0);
  bitmap.close();
  var rgba = ctx.getImageData(0, 0, side, side).data;
  var out = new Uint8Array(restEnd - 16 + side * side + 16);
  out.set(bytes.subarray(0, tableEnd), 0);
  for (var i = 0, o = tableEnd; i < side * side; i++, o++) out[o] = rgba[i * 4];
  out.set(bytes.subarray(tableEnd, restEnd), tableEnd + side * side);
  return out;
}
function fgeImageType(path) {
  var ext = (/\.([a-z0-9]+)$/i.exec(path) || [])[1];
  return { webp: "image/webp", png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg" }[(ext || "").toLowerCase()] || "";
}
// 起動中の同じパックは共有する。後回しの音は個別パックで、中断された通信を次の試行に引き継がない。
var fgeBootAudioPacks = new Map();
var fgeBootSoundBuffers = new Map();
async function fgeDecodePackedAudio(entry, signal) {
  if (!entry || typeof entry.path !== "string" || !/^audio(?:-fallback)?(?:-[0-9]+)?\.pack$/.test(entry.path) ||
      !Number.isSafeInteger(entry.offset) || entry.offset < 8 || !Number.isSafeInteger(entry.length) || entry.length <= 0) {
    throw new Error("音のパック情報が不正です");
  }
  var path = "assets/" + entry.path;
  var pending = !signal && fgeBootAudioPacks.get(path);
  if (!pending) {
    pending = fgeFetchBytes(path, signal);
    if (!signal) fgeBootAudioPacks.set(path, pending);
  }
  var bytes = await pending;
  if (signal && signal.aborted) throw new Error("音の読み込みを中止しました");
  if (String.fromCharCode.apply(null, bytes.subarray(0, 8)) !== "FGEAUD01") throw new Error("音のパックの形式に対応していません");
  if (entry.offset > bytes.length - entry.length) throw new Error("音がパックの範囲外です");
  // decodeAudioData は渡したバッファを切り離すため subarray で他の音と共有できない。
  return fgeAudio.ctx.decodeAudioData(bytes.slice(entry.offset, entry.offset + entry.length).buffer);
}
async function fgeDecodePackEntry(entry, signal) {
  try {
    return await fgeDecodePackedAudio(entry, signal);
  } catch (e) {
    if (!entry || !entry.fallback || (signal && signal.aborted)) throw e;
    return fgeDecodePackedAudio(entry.fallback, signal);
  }
}
// WhyNot: 解けない音で起動を止めない — 古い Safari は Opus を解けない。元の wav があれば取り直し、それも駄目ならその音だけ黙らせる。
async function fgeDecodeSound(s, signal) {
  var packs = fgeBundle && fgeBundle.audioPacks;
  if (packs && Object.prototype.hasOwnProperty.call(packs, s.path)) {
    if (signal) return fgeDecodePackEntry(packs[s.path], signal);
    if (!fgeBootSoundBuffers.has(s.path)) fgeBootSoundBuffers.set(s.path, fgeDecodePackEntry(packs[s.path]));
    return fgeBootSoundBuffers.get(s.path);
  }
  if (s.path.startsWith("build/licensed-audio/")) throw new Error("音のパック情報がありません");
  try {
    return await fgeAudio.ctx.decodeAudioData((await fgeFetchAsset(s.path, signal)).buffer);
  } catch (e) {
    if (fgeServedPath(s.path) === s.path || (signal && signal.aborted)) throw e;
    console.warn("[fge] " + fgeServedPath(s.path) + " を解けないので " + s.path + " を取り直す（" + (e && e.message || e) + "）");
    return await fgeAudio.ctx.decodeAudioData((await fgeFetchBytes("assets/" + s.path, signal)).buffer);
  }
}
function fgeAddSound(s, buffer) {
  fgeWarnSoundLength([s], buffer);
  fgeAddDecodedSound(s, buffer);
}
// 圧縮で頭や末尾に詰め物が残るブラウザだと、ループの継ぎ目と seconds() がデスクトップとずれる。
function fgeWarnSoundLength(sounds, buffer) {
  var s = sounds[0];
  if (s.seconds > 0 && Math.abs(buffer.duration - s.seconds) > 2 / buffer.sampleRate) {
    console.warn("[fge] 音 " + sounds.map(function (x) { return x.name; }).join("・") + " の長さが元と違う（" + buffer.duration.toFixed(5) + " 秒・元は " + s.seconds.toFixed(5) + " 秒）");
  }
}
function fgeAddDecodedSound(s, buffer) {
  var gain = fgeAudio.ctx.createGain();
  gain.connect(fgeAudio.master);
  fgeAudio.sounds.set(s.name, { buffer: buffer, gain: gain, loop: !!s.looping, pitch: 1, source: null,
    loopStart: s.loopStart || 0, loopEnd: s.loopEnd || s.seconds || 0 });
}
function fgeBitmapOf(bytes, path) {
  // WhyNot: 型を空にしない — 中身から形式を見分けるのに頼ると、ブラウザによって WebP を絵と見なさない恐れがある。
  return createImageBitmap(new Blob([bytes], { type: fgeImageType(fgeServedPath(path)) }), { premultiplyAlpha: "none", colorSpaceConversion: "none" });
}

// ── 後回しの素材（bundle.json の deferred）──
// 状態は queued → downloading →（glb を Web Worker で解く間は parsing →）downloaded（files は素材の表・絵は ImageBitmap にある）→ loaded（絵は WebLayer が登録した・音は解いた）。
// 取れなければ failed。failed は間を置いて queued へ戻す（4xx は戻さない）。
// 解き終えて生のバイトを捨てた files は released（stateOf は queued と言い、頼まれたら取り直す）。
var fgeDeferred = { entries: [], byPath: new Map(), byName: new Map(), queue: [], running: 0, started: false, wasmReady: false, bootReady: false, hiddenAt: -1 };
var fgeDeferredLimit = 2;
// WhyNot: 隠れていた間の短いタブ切り替えでは取り直さない — デスクトップでは裏でも取り続けていて、途中まで取った分を捨てる。
var fgeDeferredStaleMs = 2000;
// WhyNot: 失敗した物をすぐ取り直さない — 回線が落ちている間に毎コマの request で戻すと、取っては失敗するのを繰り返して電池を食う。
var fgeDeferredRetryMs = 5000;
// WhyNot: online だけを待たない — iOS Safari は電波が弱い間に online を出さないまま戻り、失敗した物が取られないまま残る。
var fgeDeferredSweepMs = 30000;

function fgeDeferredPrepare(bundle, files, images, sounds) {
  (bundle.deferred || []).forEach(function (d) {
    var font = /\.fontatlas$/.test(fgeNormPath(d.path));
    // フォントは名前のほかに、字の描き物が持つアトラスの texture の名前（font_<名前>）でも引く（engine が描く物の名前と照らす）。
    var names = (d.names || []).concat(font ? (d.names || []).map(function (n) { return "font_" + n; }) : []);
    var e = { path: fgeNormPath(d.path), bytes: d.bytes || 0, names: names, file: false, image: false, sounds: [], font: font,
              onMissing: d.onMissing || "", group: d.group || "", arrivalSeconds: d.arrivalSeconds || 0,
              state: "queued", why: "", arrivedAtRelease: false, permanent: false, failedAt: 0, gen: 0, abort: null, startedAt: 0 };
    fgeDeferred.entries.push(e);
    fgeDeferred.byPath.set(e.path, e);
    e.names.forEach(function (name) { fgeDeferred.byName.set(name, e); });
  });
  files.forEach(function (path) { var e = fgeDeferred.byPath.get(fgeNormPath(path)); if (e) e.file = true; });
  images.forEach(function (path) { var e = fgeDeferred.byPath.get(fgeNormPath(path)); if (e) e.image = true; });
  sounds.forEach(function (s) {
    var e = fgeDeferred.byPath.get(fgeNormPath(s.path));
    if (e) { e.sounds.push(s); fgeDeferred.byName.set(s.name, e); }
  });
}
function fgeIsDeferredPath(path) { return fgeDeferred.byPath.has(fgeNormPath(path)); }
function fgeDeferredIsDeferred(nameOrPath) { return fgeDeferred.byName.has(nameOrPath) || fgeIsDeferredPath(nameOrPath); }
function fgeDeferredEntry(nameOrPath) { return fgeDeferred.byPath.get(fgeNormPath(nameOrPath)) || fgeDeferred.byName.get(nameOrPath); }
// 後回しでない道は起動の前に全部そろっているので loaded。
// WhyNot: released を downloaded と言わない — 別のグループが同じ道を届いたと見て読み、無いバイトで Failed に固まる。
// WhyNot: 取り直す失敗（5xx・回線）を queued と言わない — fgeFetchBytes が取り直し終えた後は 30 秒の見回りまで誰も取りに行かず、engine の待ちが上限まで空振りする。描かずに進めて、裏の取り直しで届いたら差し替わる。
function fgeDeferredState(nameOrPath) {
  var e = fgeDeferredEntry(nameOrPath);
  if (!e) return "loaded";
  if (e.state === "released") return "queued";
  if (e.state === "failed") return "failed:" + (e.why || "fetch");
  return e.state;
}
// WhyNot: 絵と音とフォントのアトラスを素材の表に入っただけで「届いた」にしない — 絵とアトラスは WebLayer が上げるまで描けず、音は解くまで鳴らせない。
function fgeDeferredArrived(e) {
  if (e.state === "released") return e.arrivedAtRelease;
  return e.state === "loaded" || (e.state === "downloaded" && !e.image && !e.font && e.sounds.length === 0);
}
function fgeDeferredMissing() {
  var out = [];
  fgeDeferred.entries.forEach(function (e) {
    if (fgeDeferredArrived(e)) return;
    if (e.names.length > 0) e.names.forEach(function (n) { out.push(n); }); else out.push(e.path);
  });
  return out.join("\n");
}
var fgeDeferredMissingSeen = { text: null, gen: 0 };
function fgeDeferredMissingGen() {
  var text = fgeDeferredMissing();
  if (text !== fgeDeferredMissingSeen.text) { fgeDeferredMissingSeen.text = text; fgeDeferredMissingSeen.gen++; }
  return fgeDeferredMissingSeen.gen;
}
// WhyNot: 後回しのフォントを既定で待たない — 届くまでは最初のフォントで字を出せる（P4 の前の見え方）。待つと押した後の待ちが字の届くまで延びる。group を書いた行だけはゲームが待つと決めた物なので外さない（placeholder にすると group が黙って効かない）。
function fgeDeferredPolicy(name) {
  var e = fgeDeferred.byName.get(name);
  if (!e) return "\n";
  return (e.onMissing || (e.font && !e.group ? "placeholder" : "")) + "\n" + e.group;
}
// WhyNot: 届いたかを `deferred=all` の頁で 1 本ずつ待たない — 撮るコマの番号が、届いた順と engine の待ちでずれる。
function fgeDeferredAllArrived() {
  return fgeDeferred.entries.every(function (e) {
    return e.state === "loaded" || e.state === "downloaded" || (e.state === "failed" && e.permanent);
  });
}
function fgeDeferredRetryable(e, minAgeMs) { return e.state === "failed" && !e.permanent && performance.now() - e.failedAt >= minAgeMs; }
function fgeDeferredRequeue(e) {
  e.state = "queued";
  e.why = "";
}
// WhyNot: 前から順に頭へ入れない — 頼まれた並びが逆になる。
function fgeDeferredRequest(joined) {
  var paths = String(joined).split("\n").filter(function (p) { return p.length > 0; });
  for (var i = paths.length - 1; i >= 0; i--) {
    var e = fgeDeferred.byPath.get(fgeNormPath(paths[i]));
    if (!e) continue;
    if (fgeDeferredRetryable(e, fgeDeferredRetryMs) || e.state === "released") fgeDeferredRequeue(e);
    if (e.state !== "queued") continue;
    var at = fgeDeferred.queue.indexOf(e);
    if (at >= 0) fgeDeferred.queue.splice(at, 1);
    fgeDeferred.queue.unshift(e);
  }
  fgeDeferredPump();
}
function fgeDeferredRetryFailed(minAgeMs) {
  fgeDeferred.entries.forEach(function (e) {
    if (!fgeDeferredRetryable(e, minAgeMs)) return;
    fgeDeferredRequeue(e);
    fgeDeferred.queue.push(e);
  });
  fgeDeferredPump();
}
// WhyNot: 2D の絵の ImageBitmap を登録の後も持たない — テクスチャへ上げた後は読まれず、iOS Safari の 1 タブのメモリを食う。files にもある絵は readBytes と platformImage が使うので残す。
function fgeDeferredMarkLoaded(path) {
  var e = fgeDeferred.byPath.get(fgeNormPath(path));
  if (!e || e.state === "loaded") return;
  e.state = "loaded";
  if (e.image && !e.file) {
    var bmp = fgeImages.get(e.path);
    if (bmp) { bmp.close(); fgeImages.delete(e.path); }
  }
  fgeDeferredNote(e);
}
// WhyNot: 解き終えた後回しの files の生のバイトを持ち続けない — iOS Safari の 1 タブのメモリに、3D の部屋の glb が解いた形と二重に載る。
// WhyNot: 後回しでない道は捨てない — 起動の素材はゲームが何度でも読む前提で書かれている。ImageBitmap にした絵は空のバイトのまま残す（fgeHoldImage）。
function fgeDeferredRelease(joined) {
  String(joined).split("\n").forEach(function (path) {
    var p = fgeNormPath(path);
    var e = fgeDeferred.byPath.get(p);
    if (!e || e.state === "parsing" || fgeHeldImages.has(p) || !fgeAssets.has(p)) return;
    fgeAssets.delete(p);
    fgeGlbParsed.delete(fgePlatformKey(p));
    if (e.state === "downloaded" || e.state === "loaded") {
      e.arrivedAtRelease = fgeDeferredArrived(e);
      e.state = "released";
    }
  });
}
function fgeDeferredNote(e) {
  if (fgeDecodeTimes === null) return;
  console.log("[loadtime] deferred " + e.path + " " + e.bytes + " B " + fgeDeferredState(e.path) + " at " + performance.now().toFixed(0) + " ms" +
    (e.startedAt > 0 ? "（取り始めから " + (performance.now() - e.startedAt).toFixed(0) + " ms）" : ""));
}
// WhyNot: wasm の load だけを待って始めない — 起動の素材を取っている最中に回線を取り合い、「タッチして開始」が遅れる。
// WhyNot: 起動の素材だけを待って始めない — wasm より先に回線を使い、押してから main までが延びる。
function fgeDeferredStart() {
  if (fgeDeferred.started || !fgeDeferred.wasmReady || !fgeDeferred.bootReady) return;
  fgeDeferred.started = true;
  fgeDeferred.queue = fgeDeferred.entries.filter(function (e) { return e.state === "queued"; });
  if (fgeDeferred.entries.some(fgeGlbWorkerWants) || fgeGlbBootEntries.some(fgeGlbWorkerWants)) fgeGlbWorkerEnsure();
  fgeGlbBootParse();
  fgeDeferredPump();
}
function fgeDeferredPump() {
  if (!fgeDeferred.started) return;
  while (fgeDeferred.running < fgeDeferredLimit && fgeDeferred.queue.length > 0) {
    var e = fgeDeferred.queue.shift();
    if (e.state === "queued") fgeDeferredFetch(e);
  }
}
// WhyNot: 4xx を取り直さない — 束に無い・道の誤りで、何度取っても同じ答え。408（待ちすぎ）と 429（頼みすぎ）は回線の都合なので取り直す。
// WhyNot: 解けない素材（壊れた絵・音・形の違うアトラス）を取り直さない — 取り直しても同じ答えで、待つ側が上限まで待たされる。
function fgeIsPermanentFailure(err) {
  var status = err && err.status;
  if (typeof status === "number") return status >= 400 && status < 500 && status !== 408 && status !== 429;
  var name = err && err.name;
  return !!(err && err.permanent) || name === "EncodingError" || name === "InvalidStateError" || name === "NotSupportedError";
}
function fgeDeferredFetch(e) {
  var gen = ++e.gen;
  var ctl = typeof AbortController === "function" ? new AbortController() : null;
  e.state = "downloading";
  e.abort = ctl;
  e.startedAt = performance.now();
  fgeDeferred.running++;
  fgeDeferredReceive(e, gen, ctl ? ctl.signal : undefined).then(function () {
    if (e.gen === gen) fgeDeferredNote(e);
  }, function (err) {
    if (e.gen !== gen) return;
    e.state = "failed";
    e.why = String(err && err.message || err);
    e.permanent = fgeIsPermanentFailure(err);
    e.failedAt = performance.now();
    console.warn("[fge] 後回しの素材 " + e.path + (e.sounds.length > 0 ? "（音 " + e.sounds.map(function (s) { return s.name; }).join("・") + "）" : "") + " を取れない — " + (e.permanent ? "取り直さない" : "間を置いて取り直す") + ": " + e.why);
    fgeDeferredNote(e);
  }).then(function () {
    if (e.gen === gen) { e.abort = null; fgeDeferred.running--; }
    fgeDeferredPump();
  });
}
// WhyNot: 同じ道を名前ごとに解かない — 1 本の音を 2 つの名前で宣言すると、取るのも解くのも 2 回になる。解いた物を全部の名前で使う。
async function fgeDeferredReceive(e, gen, signal) {
  if (e.sounds.length > 0) {
    var buffer = await fgeDecodeSound(e.sounds[0], signal);
    var soundGate = fgeNetGate(e);
    if (soundGate) await soundGate;
    if (e.gen !== gen) return;
    fgeWarnSoundLength(e.sounds, buffer);
    e.sounds.forEach(function (s) { fgeAddDecodedSound(s, buffer); });
    e.state = "loaded";
    return;
  }
  var bytes = await fgeFetchAsset(e.path, signal);
  var gate = fgeNetGate(e);
  if (gate) await gate;
  if (e.gen !== gen) return;
  if (e.file) {
    fgeAssets.set(e.path, bytes);
    // WhyNot: Worker の parse を待ってから取る枠を返さない — 枠をふさぐと、後ろの素材の取り始めが parse の分だけ遅れる。
    if (!e.image && fgeGlbWorkerParse(e, gen, bytes)) return;
    fgePreholdGlbImages(e.path, bytes);
  }
  if (e.image) {
    var bitmap = await fgeBitmapOf(bytes, e.path);
    if (e.gen !== gen) { bitmap.close(); return; }
    fgeImages.set(e.path, bitmap);
  }
  e.state = "downloaded";
}

// ── 後回しの glb を Web Worker で解く（解く側は fge-glb-worker.js・wasm の側は WebLayer.Internal.GlbWorker）──
// 届いた glb を Worker で parse し終えてから downloaded にする。メインの wasm は Model3d.decode で結果を引いて組むだけ。
// Worker を使えない時（?fge=noworker・sandbox の iframe や CSP で作れない・落ちた・返らない）は今の道（メインで parse）で読む。
// WhyNot: Worker を常に起こしておかない — 2 つ目の wasm の instance がメモリを持ち続ける。頼みが 10 秒無ければ止め、次の glb で起こし直す。
var fgeGlbParsed = new Map();
var fgeGlbWorker = { worker: null, state: "off", nextId: 1, pending: new Map(), idleTimer: null, gltf: null, warned: false };
var fgeGlbWorkerIdleMs = 10000;
var fgeGlbWorkerTimeoutMs = 30000;

function fgeGlbWorkerExpected() { return fgeDeferred.entries.some(fgeGlbWorkerWants); }

// ── 起動の束の glb（後回しでない）も、押す前に Worker で解く ──
// 起動の glb は押す前に取り終えている。押す間に解いておけば、押した後のメインは写して組むだけになる。
// 結果は後回しの glb と同じ表（fgeGlbParsed）へ置く。wasm の Model3d.decode が同じ口（preparsedOf）で引く。
// WhyNot: 起動の glb の道を fgeDeferred.entries へ入れない — 取る・捨てる・再取得の道（pump・release・retry）が起動の素材にまで効いてしまう。
var fgeGlbBootEntries = [];
var fgeGlbBootByKey = new Map();
var fgeGlbBootWaitLimitMs = 300;
// 押す前に main を回す頁では、押す前の待ちに 300 ms の上限を数えない（上限は押した後の待ちを前提に決めた値で、押す前に越えるとメインでも解いて二重に払う）。
// 押した時に待っていれば、その時から 300 ms を数え直す。押す前の上限は安全の網だけ。
var fgeGlbBootPreTapLimitMs = 10000;
var fgeGlbBootLimits = [];
// WhyNot: 撮る頁（capture）では頼まない — 押さずに main を呼ぶので、メインが解く間に後回しの glb が届く量が撮るコマ（N コマ目）の場面を決めている。
// 起動の glb の解きが早く終わると場面の中身が増え、WebGL2 の頁で 64 枚の絵の上限の知らせが出る（deferred:all の頁なら今でも出る・ゲームの上限の話）。門の時刻を動かさない。
function fgeGlbBootNote(path, bytes) {
  if (!/\.glb$/i.test(path) || fgeCaptureFrame > 0) return;
  var e = { path: path, file: true, image: false, sounds: [], gen: 0, state: "queued", bytes: bytes.length, boot: true, bootBytes: bytes, waiters: [] };
  fgeGlbBootEntries.push(e);
  fgeGlbBootByKey.set(fgeNormPath(fgePlatformKey(path)), e);
}
// WhyNot: project.json が届く前に頼まない — fgeGlbWorkerGltf() は最初に読んだ字を覚え、gltf の選択肢が空のまま固まる。起動の素材がそろった後（fgeDeferredStart）だけ呼ぶ。
function fgeGlbBootParse() {
  fgeGlbBootEntries.forEach(function (e) {
    if (e.state !== "queued") return;
    if (!fgeGlbWorkerParse(e, 0, e.bootBytes)) e.state = "downloaded";
    else e.parsingId = fgeGlbWorker.nextId - 1;
  });
}
// 結果を待つ価値がある鍵か。起動の glb で、Worker が解いている最中のものだけ（後回しの glb はループの中で待たない）。
// Worker が使えない（broken・off）なら待たずにメインで解く。
function fgeGlbParsedWillWait(key) {
  var e = fgeGlbBootByKey.get(fgeNormPath(key));
  var ws = fgeGlbWorker.state;
  return e !== undefined && e.state === "parsing" && (ws === "starting" || ws === "ready");
}
// 結果が届く（または失敗・上限）まで待ってから done を呼ぶ。上限はここへ着いてから数える。
// 上限を越えたら頼みを捨ててメインで解く（後から来た結果は表に置かない）。
// WhyNot: 押した時や main を呼ぶ前に待たない — main が decode に着く頃（押して約 250 ms 後）には終わっていることが多く、先に待つと上限まで両方払う。
function fgeGlbParsedWait(key, done) {
  var e = fgeGlbBootByKey.get(fgeNormPath(key));
  if (e === undefined || e.state !== "parsing") { done(); return; }
  var limit = { timer: 0, ms: 0 };
  limit.arm = function (ms) {
    clearTimeout(limit.timer);
    limit.ms = ms;
    limit.timer = setTimeout(function () {
      var w = fgeGlbWorker;
      var p = w.pending.get(e.parsingId);
      if (p) { w.pending.delete(e.parsingId); e.fellBack = true; fgeGlbWorkerFallBack(p); }
      console.warn("[fge] 起動の glb " + e.path + " の Worker の結果を " + limit.ms + " ms 待った — メインで解く");
    }, ms);
  };
  fgeGlbBootLimits.push(limit);
  limit.arm(fgeTapState.early && !fgeSplash.tapped ? fgeGlbBootPreTapLimitMs : fgeGlbBootWaitLimitMs);
  e.waiters.push(function () {
    clearTimeout(limit.timer);
    fgeGlbBootLimits.splice(fgeGlbBootLimits.indexOf(limit), 1);
    done();
  });
}
// 押した時: 押す前から待っている結果の上限を、その時から数え直す。
function fgeGlbBootRestartLimits() {
  fgeGlbBootLimits.slice().forEach(function (limit) { limit.arm(fgeGlbBootWaitLimitMs); });
}
// 上限を越えてメインで解いた起動の glb の数（押した後も数え続ける）。
function fgeGlbBootFellBackCount() {
  return fgeGlbBootEntries.filter(function (e) { return e.fellBack; }).length;
}
function fgeGlbBootSettled(e) {
  if (!e.boot) return;
  e.bootBytes = null;
  var waiters = e.waiters;
  e.waiters = [];
  waiters.forEach(function (f) { f(); });
}
// 起動の glb の解いた形を、引いた後に表から捨てる（後回しの glb は release が捨てる。起動の素材の生のバイトは捨てない）。
function fgeGlbParsedTake(key) { if (fgeGlbBootByKey.has(fgeNormPath(key))) fgeGlbParsed.delete(fgeNormPath(key)); }

// 頁の wasm が読み込みの間に 1 度、受け渡しの道（積む → つなぐ → 表から写す）を通す時の入れ物（Worker の中の物と同じ形）。
var fgeGlbWorkerResult = null;
function fgeGlbLocalBegin() { fgeGlbWorkerResult = { strings: [], ints: null, floats: null, f64s: [], i32s: [], images: [] }; }
function fgeGlbLocalStore(key) {
  var r = fgeGlbWorkerResult;
  fgeGlbWorkerResult = null;
  var f64 = fgeGlbJoin(r.f64s, Float64Array);
  var i32 = fgeGlbJoin(r.i32s, Int32Array);
  fgeGlbParsed.set(fgeNormPath(key), { text: r.strings.join(""), strLens: new Int32Array(r.strings.map(function (s) { return s.length; })),
                                       ints: r.ints, floats: r.floats, f64: f64.all, f64Lens: f64.lens, i32: i32.all, i32Lens: i32.lens });
}
// 配列の並びを 1 本につなぎ、長さの並びを添える（fge-glb-worker.js の同じ名前の関数と同じ形）。
// WhyNot: Worker の JS と 1 つのファイルに寄せない — Worker は頁の fge-web.js を読めない（頭で window と document に触る）。
function fgeGlbJoin(arrays, Kind) {
  var lens = new Int32Array(arrays.length);
  var total = 0;
  arrays.forEach(function (a, i) { lens[i] = a.length; total += a.length; });
  var all = new Kind(total);
  var at = 0;
  arrays.forEach(function (a) { all.set(a, at); at += a.length; });
  return { all: all, lens: lens };
}
function fgeGlbParsedHas(key) { return fgeGlbParsed.has(fgeNormPath(key)); }
function fgeGlbParsedOf(key) { return fgeGlbParsed.get(fgeNormPath(key)); }

function fgeGlbWorkerWants(e) {
  return e.file && !e.image && /\.glb$/i.test(e.path) && !fgeSwitches.noworker && fgeGlbWorker.state !== "broken" && typeof Worker === "function";
}

// project.json の "gltf" の値の字（Worker の wasm が Model3d.loader と同じ読み方で選択肢にする）。
function fgeGlbWorkerGltf() {
  if (fgeGlbWorker.gltf !== null) return fgeGlbWorker.gltf;
  var text = "";
  try {
    var b = fgeAssets.get("project.json");
    var gltf = b === undefined ? undefined : JSON.parse(fgeDecoder.decode(b)).gltf;
    text = gltf === undefined ? "" : JSON.stringify(gltf);
  } catch (err) { text = ""; }
  fgeGlbWorker.gltf = text;
  return text;
}

function fgeGlbWorkerWarn(why) {
  if (fgeGlbWorker.warned) return;
  fgeGlbWorker.warned = true;
  console.warn("[fge] glb を Web Worker で解けない — メインで解く（止まりが出る）: " + why);
}

function fgeGlbWorkerEnsure() {
  var w = fgeGlbWorker;
  if (w.worker !== null || w.state === "broken") return;
  try {
    // WhyNot: ?sw=0（?fge=nosw）の頁の Worker の道に旗を付けずに起こさない — Service Worker が Worker の取る物を壊れたキャッシュから返す。
    var url = fgeVersioned("fge-glb-worker.js");
    w.worker = new Worker(fgeSwitches.sw === false ? url + (url.indexOf("?") >= 0 ? "&" : "?") + "sw=0" : url);
  } catch (err) {
    w.state = "broken";
    fgeGlbWorkerWarn("Worker を作れない（" + (err && err.message || err) + "）");
    return;
  }
  w.state = "starting";
  w.worker.onmessage = fgeGlbWorkerOnMessage;
  w.worker.onerror = function (ev) { ev.preventDefault(); fgeGlbWorkerBreak("Worker の誤り: " + (ev.message || ev)); };
  var bundle = fgeBundle || {};
  w.worker.postMessage({ type: "init", runtimeUrl: fgeVersioned("wasm-gc-runtime.js"), wasmUrl: fgeVersioned("classes.wasm"),
                         brotliUrl: bundle.wasmBrotli ? fgeVersioned(bundle.wasmBrotli) : null, brotliDecoderUrl: fgeVersioned("brotli-decode.js") });
  fgeGlbWorkerIdle();
}

// 頼む。頼めたら e を parsing にして真（届いた結果か失敗で downloaded へ移す）。
function fgeGlbWorkerParse(e, gen, bytes) {
  if (!fgeGlbWorkerWants(e)) return false;
  fgeGlbWorkerEnsure();
  var w = fgeGlbWorker;
  if (w.worker === null) return false;
  var id = w.nextId++;
  var copy = bytes.slice();
  var timer = setTimeout(function () { fgeGlbWorkerBreak(fgeGlbWorkerTimeoutMs / 1000 + " 秒返らない（" + e.path + "）"); }, fgeGlbWorkerTimeoutMs);
  e.state = "parsing";
  w.pending.set(id, { e: e, gen: gen, bytes: bytes, timer: timer });
  if (w.idleTimer !== null) { clearTimeout(w.idleTimer); w.idleTimer = null; }
  w.worker.postMessage({ type: "parse", id: id, bytes: copy.buffer, gltf: fgeGlbWorkerGltf() }, [copy.buffer]);
  return true;
}

// 頼み p を今の道（メインで parse）へ戻す。
function fgeGlbWorkerFallBack(p) {
  clearTimeout(p.timer);
  if (p.e.gen !== p.gen || p.e.state !== "parsing") return;
  // WhyNot: 起動の glb の絵を取り直さない — 取った時に fgePreholdGlbImages を通してある。
  if (!p.e.boot) fgePreholdGlbImages(p.e.path, p.bytes);
  p.e.state = "downloaded";
  if (!p.e.boot) fgeDeferredNote(p.e);
  fgeGlbBootSettled(p.e);
}

// Worker を止め、残りの頼みを全部メインへ戻す（この頁ではもう Worker を使わない）。
function fgeGlbWorkerBreak(why) {
  var w = fgeGlbWorker;
  fgeGlbWorkerWarn(why);
  w.state = "broken";
  if (w.worker !== null) { w.worker.terminate(); w.worker = null; }
  if (w.idleTimer !== null) { clearTimeout(w.idleTimer); w.idleTimer = null; }
  var pending = Array.from(w.pending.values());
  w.pending.clear();
  pending.forEach(fgeGlbWorkerFallBack);
}

function fgeGlbWorkerIdle() {
  var w = fgeGlbWorker;
  if (w.pending.size > 0 || w.worker === null) return;
  if (w.idleTimer !== null) clearTimeout(w.idleTimer);
  w.idleTimer = setTimeout(function () {
    w.idleTimer = null;
    if (w.pending.size > 0 || w.worker === null) return;
    // WhyNot: まだ取っている glb がある間は止めない — 4G で 10 秒より後に届くと、起こしたばかりの Worker を止めて wasm を起こし直す。
    if (fgeDeferred.entries.some(function (e) { return fgeGlbWorkerWants(e) && (e.state === "queued" || e.state === "downloading"); })) { fgeGlbWorkerIdle(); return; }
    w.worker.terminate();
    w.worker = null;
    if (w.state !== "broken") w.state = "off";
  }, fgeGlbWorkerIdleMs);
}

function fgeGlbWorkerCloseImages(m) {
  (m.images || []).forEach(function (g) { g.bitmap.close(); });
}

function fgeGlbWorkerOnMessage(ev) {
  var m = ev.data;
  var w = fgeGlbWorker;
  if (m.type === "log") { (m.level === "error" ? console.error : console.warn)("[glb-worker] " + m.text); return; }
  if (m.type === "ready") { if (w.state === "starting") w.state = "ready"; return; }
  if (m.type === "broken") { fgeGlbWorkerBreak("wasm を起こせない（" + m.why + "）"); return; }
  var p = w.pending.get(m.id);
  if (!p) { fgeGlbWorkerCloseImages(m); return; }
  w.pending.delete(m.id);
  if (m.type === "failed") {
    fgeGlbWorkerFallBack(p);
  } else if (p.e.gen === p.gen && p.e.state === "parsing") {
    clearTimeout(p.timer);
    var key = fgePlatformKey(p.e.path);
    fgeGlbParsed.set(key, { text: m.text, strLens: m.strLens, ints: m.ints, floats: m.floats, f64: m.f64, f64Lens: m.f64Lens, i32: m.i32, i32Lens: m.i32Lens });
    m.images.forEach(function (g) {
      var id = fgeNormPath(key + "#image" + g.index);
      fgeAdoptImage(id, g.bitmap);
    });
    p.e.state = "downloaded";
    if (!p.e.boot) fgeDeferredNote(p.e);
    fgeGlbBootSettled(p.e);
  } else {
    clearTimeout(p.timer);
    fgeGlbWorkerCloseImages(m);
  }
  fgeGlbWorkerIdle();
}
function fgeDeferredRestart(e) {
  e.gen++;
  if (e.abort) e.abort.abort();
  e.abort = null;
  e.state = "queued";
  fgeDeferred.running--;
  fgeDeferred.queue.unshift(e);
}
function fgeWireDeferred() {
  window.addEventListener("online", function () { fgeDeferredRetryFailed(0); });
  setInterval(function () { if (!document.hidden) fgeDeferredRetryFailed(fgeDeferredRetryMs); }, fgeDeferredSweepMs);
  // WhyNot: 裏から戻った時に取りかけの物を待ち続けない — iOS Safari は裏で通信を止め、切れた fetch が返らないままになる事がある。
  document.addEventListener("visibilitychange", function () {
    if (document.hidden) { fgeDeferred.hiddenAt = performance.now(); return; }
    var hiddenAt = fgeDeferred.hiddenAt;
    fgeDeferred.hiddenAt = -1;
    fgeDeferredRetryFailed(0);
    if (hiddenAt < 0 || performance.now() - hiddenAt < fgeDeferredStaleMs) return;
    fgeDeferred.entries.filter(function (e) { return e.state === "downloading" && e.startedAt < hiddenAt; })
      .reverse().forEach(fgeDeferredRestart);
    fgeDeferredPump();
  });
}

// WhyNot: 全部を同時に取りに行かない — 数十本を一度に投げると、スマホの回線で途中の物が切れやすくなる。
async function fgeEachLimited(items, limit, fn) {
  var next = 0;
  var workers = [];
  for (var w = 0; w < Math.min(limit, items.length); w++) {
    workers.push((async function () {
      while (next < items.length) {
        var item = items[next++];
        await fn(item);
      }
    })());
  }
  await Promise.all(workers);
}

// ── 起動の進み（起動の素材と wasm を、回線に乗る量の重みで 1 本の棒にする）──
// WhyNot: 素材の本数だけで棒を動かさない — wasm は 1 本で起動に取る量の半分ほどがあり、棒が満ちてから長く待たせる。
var fgeBootLoad = null;
function fgeBootProgressInit(bundle, fallbackTotal) {
  var boot = bundle.boot;
  fgeBootLoad = { boot: boot && boot.wasm > 0 ? boot : null, base: fgeLoadLog.bytes,
                  wasmDone: 0, assetsEnd: false, done: 0, total: fallbackTotal };
  fgeBootProgress();
}
function fgeBootProgress() {
  var s = fgeBootLoad;
  if (s === null) return;
  var phase = s.assetsEnd ? "loading code..." : "loading assets...";
  if (s.boot === null) { fgeProgress(phase, s.done, s.total); return; }
  var b = s.boot;
  var assets = s.assetsEnd || b.assets <= 0 ? 1 : Math.min(1, (fgeLoadLog.bytes - s.base) / b.assets);
  var wasm = Math.min(1, s.wasmDone / b.wasm);
  fgeProgress(phase, assets * b.assetsWire + wasm * b.wasmWire, b.assetsWire + b.wasmWire);
}
// fgeCountWasmFetch は、次に url を取る fetch の Response の複製を読んで、届いたバイト数を onBytes へ渡す。
// WhyNot: gzip の道では wasm を自前で取ってバイト列を TeaVM へ渡さない — TeaVM の load は道を渡した時だけ compileStreaming で届きながらコンパイルし、
// ブラウザは fetch の URL に紐づけてコンパイル済みのコードを持ち越す。元の Response は TeaVM へそのまま渡し、複製だけを数える。
function fgeCountWasmFetch(url, onBytes) {
  var plain = window.fetch;
  window.fetch = function (input, init) {
    if (input !== url) return plain.apply(this, arguments);
    window.fetch = plain;
    return plain.call(this, input, init).then(function (res) {
      if (res.ok && res.body && typeof res.clone === "function") {
        var reader = res.clone().body.getReader();
        var pump = function () {
          return reader.read().then(function (r) {
            if (r.done) return;
            onBytes(r.value.byteLength);
            return pump();
          });
        };
        pump().catch(function () { /* 数えるのを諦めるだけ（取るのは TeaVM 側） */ });
      }
      return res;
    });
  };
}

// fgeLoadWasm は wasm を読んで TeaVM の instance を返す。束が brotli の版（wasmBrotli）を持てば、それと解き手を取って頁で解く。
// WhyNot: brotli の版を取れない・解けない時に止めない — 解き手の読み込みや解く途中で落ちても、gzip の classes.wasm で同じ物が動く。
// WhyNot: wasm を読めない（WebAssembly GC が無い）時に gzip で取り直さない — 同じ wasm なので結果は変わらず、量だけ増える。
// WhyNot: brotli の道でコンパイル済みのコードの持ち越しを諦める — バイト列を渡すと 2 回目もコンパイルし直すが、Chrome は関数を初めて呼ぶ時にコンパイルするので
// 一括のコンパイルは 30 ms ほどで、回線の 1.3 MB（4G で 6 秒）の方が重い。
// WhyNot: 届いた物を必ず解かない — 置き場が .br を Content-Encoding: br で配るとブラウザがもう解いていて、頭が wasm の印（\0asm）になる。
function fgeLoadWasm(bundle, wasmUrl, onBytes) {
  var plain = function () {
    fgeCountWasmFetch(wasmUrl, onBytes);
    return TeaVM.wasmGC.load(wasmUrl);
  };
  if (!bundle.wasmBrotli) return plain();
  return fgeFetchCounted(fgeVersioned(bundle.wasmBrotli), onBytes, function (first) {
    // 展開済みの wasm は 0 で始まる。圧縮されたままなら受信中にデコーダーも取る。
    if (first !== 0) return fgeLoadScript("brotli-decode.js");
  }).then(async function (buffer) {
    var started = performance.now();
    var bytes = new Int8Array(buffer);
    if (bytes.length >= 4 && bytes[0] === 0 && bytes[1] === 0x61 && bytes[2] === 0x73 && bytes[3] === 0x6d) return bytes;
    if (bytes[0] === 0) await fgeLoadScript("brotli-decode.js");
    var raw = BrotliDecode(bytes);
    if (fgeDecodeTimes !== null) console.log("[loadtime] wasm の brotli を解いた " + (performance.now() - started).toFixed(0) + " ms");
    return raw;
  }).then(function (raw) { return TeaVM.wasmGC.load(raw); }, function (e) {
    console.warn("[fge] brotli の wasm を使えない — gzip の classes.wasm を取る: " + (e && e.message || e));
    if (fgeBootLoad) fgeBootLoad.wasmDone = 0;
    return plain();
  });
}
// fgeFetchCounted は url を取り、届いたバイト数を順に onBytes へ渡して、全部を ArrayBuffer で返す。
async function fgeFetchCounted(url, onBytes, onFirstByte) {
  var res = await fetch(url);
  if (!res.ok) throw new Error(url + " を取れない（" + res.status + "）");
  var reader = res.body.getReader();
  var chunks = [];
  var total = 0;
  for (;;) {
    var r = await reader.read();
    if (r.done) break;
    if (total === 0 && r.value.byteLength) await onFirstByte(r.value[0]);
    chunks.push(r.value);
    total += r.value.byteLength;
    onBytes(r.value.byteLength);
  }
  var out = new Uint8Array(total);
  var at = 0;
  chunks.forEach(function (c) { out.set(c, at); at += c.byteLength; });
  return out.buffer;
}
function fgeLoadScript(name) {
  return new Promise(function (resolve, reject) {
    var s = document.createElement("script");
    s.src = fgeVersioned(name);
    s.onload = resolve;
    s.onerror = function () { reject(new Error(name + " を読めない")); };
    document.head.appendChild(s);
  });
}

// ── 落ちた時の関数名（classes.names）──
// 書き出しは wasm の名前の区画を classes.names へ抜いて配る（量を減らすため）。stack の wasm-function[番号] に名前を付けて console へ出す。
var fgeWasmNames = null;
function fgeLoadWasmNames() {
  if (fgeWasmNames === null) {
    fgeWasmNames = fgeFetchBytes("classes.names").then(fgeParseWasmNames, function () { return null; });
  }
  return fgeWasmNames;
}
// 名前の区画の中身（小区画 1 = 関数の名前の表）を、関数の番号 → 名前にする。
function fgeParseWasmNames(bytes) {
  var at = 0;
  var leb = function () {
    var v = 0, shift = 0, b;
    do { b = bytes[at++]; v += (b & 0x7f) * Math.pow(2, shift); shift += 7; } while (b & 0x80);
    return v;
  };
  var names = new Map();
  while (at < bytes.length) {
    var id = bytes[at++];
    var size = leb();
    var end = at + size;
    if (id === 1) {
      for (var n = leb(); n > 0; n--) {
        var index = leb();
        var len = leb();
        names.set(index, fgeDecoder.decode(bytes.subarray(at, at + len)));
        at += len;
      }
    }
    at = end;
  }
  return names;
}
// 画面の知らせが stack を含む時（main の例外など）はそこにも名前を付け、message だけの時（error のイベント）は console にだけ出す。
// WhyNot: 名前を取ってから止まった知らせを出さない — 取れない（回線が切れた・古い書き出し）と知らせ自体が出なくなる。先に出し、名前は後から足す。
function fgeNameWasmFrames(text) {
  if (typeof text !== "string" || !/wasm-function\[\d+\]/.test(text)) return;
  fgeLoadWasmNames().then(function (names) {
    if (!names) return;
    var named = text.replace(/wasm-function\[(\d+)\]/g, function (frame, index) {
      var name = names.get(Number(index));
      return name ? frame + " " + name : frame;
    });
    console.error("[fge] 関数名を付けた stack:\n" + named);
    var el = document.getElementById("fge-error");
    if (el && el.textContent === text) el.textContent = named;
  });
}

async function fgeBoot() {
  fgeCanvas = document.getElementById("fge-canvas");
  var bundle = JSON.parse(fgeDecoder.decode(await fgeFetchBytes("bundle.json")));
  fgeBundle = bundle;
  if (bundle.webgl2Only) {
    fgeWantWebGpu = false;
    console.log("[backend] webgl2: web.backend で固定");
  }
  Object.keys(bundle.glbImages || {}).forEach(function (glb) { fgeGlbImageIds.set(fgeNormPath(glb), bundle.glbImages[glb]); });
  document.title = bundle.title || document.title;
  fgeGameId = bundle.id || "game";
  fgeWeb.virtualPad = bundle.virtualPad || null;
  fgeWeb.touchGestures = bundle.touchGestures || null;
  fgeWeb.orientation = bundle.orientation || "any";
  fgeTranscoded = bundle.transcoded || {};
  if (bundle.design && bundle.design.w > 0 && bundle.design.h > 0) {
    fgeCaptureDesign = bundle.design;
    document.documentElement.style.setProperty("--fge-aspect", String(bundle.design.w / bundle.design.h));
  }
  fgeSplashInit(bundle);
  if (fgeWeb.virtualPad) fgeBuildPad(fgeWeb.virtualPad);
  fgeApplyLayout();
  window.addEventListener("resize", fgeApplyLayout);
  if (fgeCoarseQuery && fgeCoarseQuery.addEventListener) fgeCoarseQuery.addEventListener("change", fgeApplyLayout);
  var allFiles = bundle.files || [];
  var allSounds = bundle.sounds || [];
  var allImages = bundle.images || [];
  allSounds.forEach(function (s) { if (s.seconds > 0) fgeAudio.manifestSeconds.set(s.name, s.seconds); });
  fgeDeferredPrepare(bundle, allFiles, allImages, allSounds);
  fgeWireDeferred();
  var files = allFiles.filter(function (path) { return !fgeIsDeferredPath(path); });
  var sounds = allSounds.filter(function (s) { return !fgeIsDeferredPath(s.path); });
  var images = allImages.filter(function (path) { return !fgeIsDeferredPath(path); });
  var inFiles = new Set(files);
  var total = files.length + sounds.length + images.filter(function (path) { return !inFiles.has(path); }).length;
  var done = 0;
  // WhyNot: 押した後に音を解かない — 止まったままの AudioContext でも decodeAudioData は使えるので、素材を取る間に解き終えておく。
  var Ctx = window.AudioContext || window.webkitAudioContext;
  fgeAudio.ctx = new Ctx();
  fgeAudio.master = fgeAudio.ctx.createGain();
  fgeAudio.monitor = fgeAudio.ctx.createGain();
  fgeAudio.monitor.gain.value = fgeAudio.monitorGain;
  fgeAudio.master.connect(fgeAudio.monitor);
  fgeAudio.monitor.connect(fgeAudio.ctx.destination);
  if (window.parent && window.parent !== window) {
    try { window.parent.postMessage({ type: "fge:monitor-audio-ready" }, "*"); } catch (e) { /* 親へ送れない */ }
  }
  // WhyNot: wasm を押した後に取らない — 押してから最初のコマまでに取る・compile・instantiate が全部乗る。main は GL の文脈を作った後（押した後）に呼ぶ。
  var wasmFailed = null;
  var wasmUrl = fgeVersioned("classes.wasm");
  var onWasmBytes = function (n) { if (fgeBootLoad) { fgeBootLoad.wasmDone += n; fgeBootProgress(); } };
  var wasmLoad = fgeLoadWasm(bundle, wasmUrl, onWasmBytes).then(function (teavm) {
    if (fgeDecodeTimes !== null) console.log("[loadtime] wasm を読み終えた " + performance.now().toFixed(0) + " ms");
    // WhyNot: 数えた量だけで wasm の分を満たさない — 複製を読むのに失敗すると、棒が wasm の分を残したまま止まって見える。
    if (fgeBootLoad && fgeBootLoad.boot) { fgeBootLoad.wasmDone = fgeBootLoad.boot.wasm; fgeBootProgress(); }
    fgeDeferred.wasmReady = true;
    fgeDeferredStart();
    return teavm;
  }, function (e) {
    wasmFailed = "このブラウザは WebAssembly GC か wasm の例外の新しい形（exnref）に対応していないか、wasm を読めません（Chrome・Edge・Firefox・Safari を最新の版にして開いてください）: " + (e && e.message || e);
    fgeShow("fge-start", false);
    fgeError(wasmFailed);
    return null;
  });
  fgeBootProgressInit(bundle, total);
  var jobs = files.map(function (path) {
    return async function () {
      var bytes = await fgeFetchAsset(path);
      fgeAssets.set(fgeNormPath(path), bytes);
      fgePreholdGlbImages(fgeNormPath(path), bytes);
      fgeGlbBootNote(fgeNormPath(path), bytes);
    };
  }).concat(sounds.map(function (s) {
    return async function () {
      var buffer;
      try {
        buffer = await fgeDecodeSound(s);
      } catch (e) {
        console.error("[fge] 音 " + s.name + "（" + s.path + "）を解けない — この音は鳴らさない: " + (e && e.message || e));
        return;
      }
      fgeAddSound(s, buffer);
    };
  }));
  await fgeEachLimited(jobs, 6, async function (job) {
    await job();
    fgeBootLoad.done = ++done;
    fgeBootProgress();
  });
  fgeBootAudioPacks.clear();
  fgeBootSoundBuffers.clear();
  // WhyNot: files にもある絵を取り直さない — 同じ URL を 2 回運ぶ。readBytes のために生のバイトが表に残るメモリは、3D の入口の速さを問わない範囲として受ける。
  await fgeEachLimited(images, 6, async function (path) {
    var kept = fgeAssets.get(fgeNormPath(path));
    fgeImages.set(fgeNormPath(path), await fgeBitmapOf(kept || await fgeFetchAsset(path), path));
    if (!kept) { fgeBootLoad.done = ++done; fgeBootProgress(); }
  });
  fgeDeferred.bootReady = true;
  fgeDeferredStart();
  if (wasmFailed !== null) return;
  fgeBootLoad.assetsEnd = true;
  fgeBootProgress();
  // WhyNot: 素材がそろっただけで「押して始める」を出さない — 押した後に wasm を待つ間、何も無い画面で待たせる（4G で 10 秒あった）。
  if (await wasmLoad === null) return;
  fgeSplashReady();
  try { fgeServiceWorkerStart(bundle); } catch (e) { console.warn("[fge] Service Worker を扱えない — 毎回ネットから取る: " + (e && e.message || e)); }
  if (fgeDecodeTimes !== null) console.log("[loadtime] タッチして開始まで " + performance.now().toFixed(0) + " ms");
  // WhyNot: 音を起こすのを await の後にしない — Safari は押した操作の処理の中で resume しないと断る版がある。
  // WhyNot: pointerdown で待たない — 指の pointerdown はユーザーの操作に数えられず（HTML の決まり）、Chrome は resume を断る。
  // WhyNot: click だけで待たない — iOS の Safari は押せる要素（ボタン・リンク・cursor: pointer）の上でしか指のタップを click にしないので、最初のタップが届かない。
  // 指の pointerup と touchend は操作に数えられる。
  var events = ["keydown", "click", "pointerup", "touchend"];
  // 押した操作の中でしか出来ない仕事（音・押した印・起動画面の波紋）。押す前に main を回す頁もそうでない頁も同じ。
  var onTapped = function (e) {
    fgeNoteTapTime(e);
    // iOS の消音スイッチで WebAudio が黙らないように（Safari 17 以降）。
    try { if (navigator.audioSession) navigator.audioSession.type = "playback"; } catch (err) { /* 無い版 */ }
    fgeAudio.ctx.resume();
    fgeAudio.started = true;
    fgeNoteTap();
    fgeNoteAtTap();
    fgeNetStartClock();
    fgeSplashTapped(e);
    fgeAfterTapStart();
  };
  var persistStorage = function () {
    if (navigator.storage && navigator.storage.persist) {
      navigator.storage.persist().then(function (granted) {
        console.log("[fge] storage.persist: " + (granted ? "granted（セーブは消されにくい）" : "denied（ブラウザが容量に困るとセーブが消えうる）"));
      }, function () { /* 頼めない頁 */ });
    }
  };
  var callMain = async function (teavm) {
    // 同じタスク内で main を呼ぶと、最初の描画までゲージが開始しない。
    if (fgeSplash.tapped && fgeCaptureFrame <= 0 && !document.hidden && !fgeAfterTap.showing) {
      fgeSplashDraw();
      await new Promise(function (resolve) {
        var timeout = setTimeout(resolve, 150);
        requestAnimationFrame(function () {
          requestAnimationFrame(function () { clearTimeout(timeout); resolve(); });
        });
      });
    }
    window.fgeBootTimes.mainAt = performance.now();
    try {
      teavm.exports.main([]);
    } catch (e) {
      fgeError("止まりました: " + (e && e.stack || e));
    }
  };
  if (fgeStartsBeforeTap()) {
    // 押す前に main を呼ぶ道。ループの前の仕事（Doc・絵とフォント・device・先作り）が押すまでの間に済み、最初のコマの計算と描きも押すまでの間に済み、押した後は最初の present だけになる。
    // wasm は最初のコマを計算して描いた後、最初の present（Browser.framePresented）の前で押されるまで止まる。入力の配線は押した処理の中 — 押す前に配線すると、押した操作が最初のコマへ届いてタイトルが飛ぶ。
    // WhyNot: 押す前に wasm が使う物（canvas の大きさ・WebGL2 の文脈）は押す前に用意する — main がそれを読む。
    var wasm0 = await wasmLoad;
    if (wasm0 === null) return;
    fgeResizeCanvas();
    new ResizeObserver(fgeResizeCanvas).observe(fgeCanvas);
    window.addEventListener("resize", fgeResizeCanvas);
    if (!fgeWantWebGpu) fgeInitWebGl2();
    fgeWirePointerLockError();
    fgeTapState.early = true;
    fgeTapState.holding = true;
    var tappedEarly = new Promise(function (resolve) {
      var go = function (e) {
        if (e.type === "pointerup" && e.pointerType === "mouse") return;
        onTapped(e);
        fgeTapState.holding = false;
        // 押した時に最初のコマの描きが済んで待っていたら、最初の present はすぐ出るので「starting up...」のまま。まだ main の途中なら、その時点の段と進みを出す。
        if (fgeTapState.held !== null && window.fgeBootTimes.gateAt < 0) fgeProgress.apply(null, fgeTapState.held);
        fgeTapState.held = null;
        fgeGlbBootRestartLimits();
        fgeWireInput();
        fgeWireMouseCapture();
        fgeApplyFullscreen();
        // 最初のコマが押す前に宣言した lock を、押した操作の中で当て直す。指のタップでは当てない（fgeSetMouseCaptured の WhyNot と同じ）。
        if (e.pointerType || e.type === "touchend") fgePointer.touch = e.pointerType === "touch" || e.type === "touchend";
        if (!fgePointer.touch) fgeRequestMouseCapture();
        events.forEach(function (name) { window.removeEventListener(name, go); });
        resolve();
      };
      events.forEach(function (name) { window.addEventListener(name, go); });
      fgeAutoStartIfAsked(go, events);
    });
    // 押す処理を登録した後に main の最初の長い塊が走るように、次の task で呼ぶ。
    setTimeout(function () { callMain(wasm0); }, 0);
    await tappedEarly;
    persistStorage();
    return;
  }
  if (fgeCaptureFrame <= 0) await new Promise(function (resolve) {
    var go = function (e) {
      if (e.type === "pointerup" && e.pointerType === "mouse") return;
      onTapped(e);
      events.forEach(function (name) { window.removeEventListener(name, go); });
      resolve();
    };
    events.forEach(function (name) { window.addEventListener(name, go); });
    fgeAutoStartIfAsked(go, events);
  });
  persistStorage();

  fgeResizeCanvas();
  new ResizeObserver(fgeResizeCanvas).observe(fgeCanvas);
  window.addEventListener("resize", fgeResizeCanvas);
  // WebGPU で描く頁は文脈を取らずに main を呼ぶ（main が準備を全部済ませてから webgpu の文脈を取る。準備で落ちれば Browser.initWebGl2 が取る）。
  if (!fgeWantWebGpu) fgeInitWebGl2();
  fgeWireInput();
  fgeWirePointerLockError();
  fgeWireMouseCapture();
  var teavm = await wasmLoad;
  if (teavm === null) return;
  if (fgeSwitches.deferred === "all") {
    var waitUntil = performance.now() + 60000;
    while (!fgeDeferredAllArrived()) {
      if (performance.now() > waitUntil) {
        fgeError("頁の旗 deferred:all: 60 秒待っても届かない後回しの素材がある: " + fgeDeferred.entries.filter(function (e) {
          return !(e.state === "loaded" || e.state === "downloaded" || (e.state === "failed" && e.permanent));
        }).map(function (e) { return e.path + "（" + e.state + "）"; }).join("・"));
        return;
      }
      await new Promise(function (resolve) { setTimeout(resolve, 50); });
    }
  }
  fgeNetStartClock();
  await callMain(teavm);
}

// ── Service Worker（2 回目からの起動。中身は engine_web/js/fge-sw.js・docs/web-export.md の「起動の始まりと 2 回目からの起動」）──
// WhyNot: 起動の前に登録しない — 登録と Service Worker の起動が、起動の素材や wasm と回線と CPU を取り合う。
// WhyNot: 登録や外す処理の例外で起動を止めない — Service Worker が無くても頁は今まで通り動く。sandbox の iframe では navigator.serviceWorker を読むだけで例外になる。
// WhyNot: 撮る頁（旗 capture）では登録しない — 描き出しの検査が前の書き出しのキャッシュを持ち越さないように。
// WhyNot: updateViaCache を既定にしない — 直した sw.js が置き場の max-age の間届かず、壊れた Service Worker が残る。開くたびに sw.js の確かめが 1 本増える。
// WhyNot: Service Worker を通らなかった物（workerStart が 0）だけを送らない — ドメインの根の別のゲームの Service Worker を通った物も、自分のキャッシュには無い。
function fgeServiceWorkerStart(bundle) {
  if (!("serviceWorker" in navigator) || fgeCaptureFrame > 0) return;
  var scope = new URL("./", location.href).href;
  if (!bundle.serviceWorker || !fgeSwitches.sw) {
    fgeServiceWorkerRemove(scope);
    return;
  }
  var mine = new URL("sw.js", location.href).href;
  var isMine = function () { var c = navigator.serviceWorker.controller; return !!c && c.scriptURL === mine; };
  navigator.serviceWorker.register("sw.js", { scope: "./", updateViaCache: "none" }).then(function () {
    if (isMine()) { fgeServiceWorkerReport(scope); return; }
    var onChange = function () {
      if (!isMine()) return;
      navigator.serviceWorker.removeEventListener("controllerchange", onChange);
      fgeServiceWorkerReport(scope);
    };
    navigator.serviceWorker.addEventListener("controllerchange", onChange);
  }, function (e) {
    console.warn("[fge] Service Worker を登録できない — 毎回ネットから取る: " + (e && e.message || e));
  });
}
// WhyNot: 束の id で絞って消さない — id を替えて書き出し直した時の古い id のキャッシュが残る。書き出しのフォルダの道で絞る（fge-sw.js と同じ）。
function fgeServiceWorkerRemove(scope) {
  navigator.serviceWorker.getRegistration(scope).then(function (reg) {
    if (reg && reg.scope === scope) return reg.unregister();
  }).catch(function () { /* 外せない時は次に開いた時に外す */ });
  try {
    if (!window.caches) return;
  } catch (e) { return; }
  var mine = ":" + new URL(scope).pathname + ":";
  caches.keys().then(function (names) {
    return Promise.all(names.filter(function (n) { return n.indexOf("fge-sw:") === 0 && n.indexOf(mine) > 0; }).map(function (n) { return caches.delete(n); }));
  }).catch(function () { /* 消せない時は次に開いた時に消す */ });
}
function fgeServiceWorkerReport(scope) {
  var sent = new Set();
  var pick = function (list) {
    return list.filter(function (e) {
      return e.name.indexOf(scope) === 0 && /[?&]v=/.test(e.name) && !sent.has(e.name);
    }).map(function (e) { sent.add(e.name); return e.name; });
  };
  var post = function (urls) {
    var sw = navigator.serviceWorker.controller;
    if (sw && sw.scriptURL === new URL("sw.js", location.href).href && urls.length > 0) sw.postMessage({ type: "fge-sw-cache", urls: urls });
  };
  post([location.href].concat(pick(performance.getEntriesByType("resource"))));
  try {
    new PerformanceObserver(function (l) { post(pick(l.getEntries())); }).observe({ type: "resource" });
  } catch (e) { /* 観られない版は次に開いた時に入る */ }
}

// ?fge=autostart: 押されるのを待たずに、押した時と同じ処理で始める（台本を直す道具の iframe が読み直すたびに押させない）。
// WhyNot: 音を諦めない — 親の頁が iframe に allow="autoplay" を渡していれば、押さなくても resume が通る。通らなければ次に押した操作で起こす。
function fgeAutoStartIfAsked(go, events) {
  if (!fgeSwitches.autostart) return;
  go({ type: "autostart", timeStamp: 0 });
  var overlay = null;
  var hideOverlay = function () {
    if (!overlay) return;
    overlay.remove();
    overlay = null;
  };
  var wake = function () {
    if (fgeAudio.ctx) fgeAudio.ctx.resume();
    hideOverlay();
    events.forEach(function (name) { window.removeEventListener(name, wake); });
  };
  events.forEach(function (name) { window.addEventListener(name, wake); });
  var ctx = fgeAudio.ctx;
  if (!ctx) return;
  if (typeof ctx.addEventListener === "function") {
    ctx.addEventListener("statechange", function () {
      if (ctx.state === "running") hideOverlay();
    });
  }
  // Firefox 等の Autoplay 制限で音が止まったままの時だけ、うっすらカバーを掛けて 1 クリックで音を起こせるようにする。
  setTimeout(function () {
    if (!ctx || ctx.state === "running" || document.hidden || overlay) return;
    var el = document.createElement("div");
    el.id = "fge-audio-unlock";
    el.setAttribute("role", "button");
    el.setAttribute("tabindex", "0");
    el.setAttribute("aria-label", "クリックして音を有効にする");
    el.style.cssText =
      "position:fixed;inset:0;z-index:9999;display:flex;align-items:center;justify-content:center;" +
      "background:rgba(15,20,30,0.42);backdrop-filter:blur(1.5px);-webkit-backdrop-filter:blur(1.5px);" +
      "cursor:pointer;user-select:none;transition:opacity 160ms ease;";
    var pill = document.createElement("div");
    pill.style.cssText =
      "display:inline-flex;align-items:center;gap:8px;padding:10px 18px;border-radius:999px;" +
      "background:rgba(17,22,34,0.88);border:1px solid rgba(165,180,252,0.45);color:#eef2f9;" +
      "font:600 13px/1.2 -apple-system,BlinkMacSystemFont,'Hiragino Sans',sans-serif;" +
      "box-shadow:0 8px 24px rgba(0,0,0,0.38);";
    pill.innerHTML =
      '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" aria-hidden="true">' +
      '<path d="M11 5L6 9H3v6h3l5 4V5z" fill="currentColor" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round"/>' +
      '<path d="M15.3 9.2a4.2 4.2 0 0 1 0 5.6M18.3 6.6a7.8 7.8 0 0 1 0 10.8" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/>' +
      "</svg><span>クリックして音を有効にする</span>";
    el.appendChild(pill);
    var stop = function (e) { e.stopPropagation(); };
    var unlock = function (e) {
      e.stopPropagation();
      e.preventDefault();
      wake();
    };
    el.addEventListener("pointerdown", stop);
    el.addEventListener("mousedown", stop);
    el.addEventListener("touchstart", stop, { passive: true });
    el.addEventListener("click", unlock);
    el.addEventListener("pointerup", unlock);
    el.addEventListener("touchend", unlock);
    el.addEventListener("keydown", function (e) {
      if (e.key === "Enter" || e.key === " ") unlock(e);
    });
    document.body.appendChild(el);
    overlay = el;
  }, 150);
}

function fgeNoteTapTime(e) {
  var t = window.fgeBootTimes;
  t.tapAt = performance.now();
  t.tapEventAt = e && e.timeStamp > 0 ? e.timeStamp : t.tapAt;
  requestAnimationFrame(function () { t.tapPaintAt = performance.now(); });
}

function fgeNoteTap() {
  if (fgeDecodeTimes === null || fgeLoadLog.tapped) return;
  fgeLoadLog.tapped = true;
  var got = fgeDeferred.entries.filter(function (e) { return e.state === "parsing" || e.state === "downloaded" || e.state === "loaded"; });
  var deferredBytes = got.reduce(function (a, e) { return a + e.bytes; }, 0);
  console.log("[loadtime] 押すまでに取った量 " + fgeLoadLog.bytes + " B（起動の素材 " + (fgeLoadLog.bytes - deferredBytes) + " B・後回し " + got.length + "/" +
    fgeDeferred.entries.length + " 本 " + deferredBytes + " B・wasm は別）at " + performance.now().toFixed(0) + " ms");
}

// WhyNot: load だけを待たない — index.html の起動役は version.txt を確かめてからこの js を読むので、読み終えた時には load が済んでいることがある。
function fgeStart() { fgeBoot().catch(function (e) { fgeError("起動できません: " + (e && e.stack || e)); }); }
if (document.readyState === "complete") fgeStart(); else window.addEventListener("load", fgeStart);

// ── ブラウザ WebSocket ブリッジ（バイナリ送受信・fge.web.WebSocket から呼ぶ）──
var fgeWsTable = [null];
function fgeWsConnect(url) {
  var id = fgeWsTable.length;
  var entry = { ws: null, state: 0, inbox: [] };
  fgeWsTable.push(entry);
  try {
    var ws = new WebSocket(url);
    ws.binaryType = "arraybuffer";
    entry.ws = ws;
    ws.onopen = function () { entry.state = 1; };
    ws.onmessage = function (ev) {
      if (ev.data instanceof ArrayBuffer) {
        entry.inbox.push(new Int8Array(ev.data));
      } else if (typeof ev.data === "string") {
        entry.inbox.push(new Int8Array(new TextEncoder().encode(ev.data).buffer));
      }
    };
    ws.onerror = function () { if (entry.state === 0) entry.state = 2; };
    ws.onclose = function () { entry.state = 2; };
  } catch (e) {
    entry.state = 2;
  }
  return id;
}
function fgeWsState(id) {
  var entry = fgeWsTable[id];
  return entry ? entry.state : 2;
}
function fgeWsSend(id, bytes) {
  var entry = fgeWsTable[id];
  if (!entry || !entry.ws || entry.ws.readyState !== 1) return false;
  try {
    entry.ws.send(bytes);
    return true;
  } catch (e) {
    return false;
  }
}
function fgeWsPoll(id) {
  var entry = fgeWsTable[id];
  if (!entry || entry.inbox.length === 0) return null;
  return entry.inbox.shift();
}
function fgeWsClose(id) {
  var entry = fgeWsTable[id];
  if (!entry) return;
  entry.state = 2;
  if (entry.ws) {
    try { entry.ws.close(); } catch (e) { }
    entry.ws = null;
  }
}
