package fge.live2d.web;

import org.teavm.jso.JSBody;

import java.util.Arrays;

/**
 * TeaVM (WebAssembly) 用 Live2D Cubism Core バインディング。
 * window.Live2DCubismCore（live2dcubismcore.min.js）を整数ハンドル経由で呼び出し、
 * JSObject を Flix 側へ一切漏らさずプリミティブ配列・String のみを受け渡す。
 *
 * 1 フレームあたり JS↔Wasm 境界越えは最大 7 回（全 Drawable をフラット配列で一括転送）に抑え、
 * 1 エントリメモ化により passPlan と view が同じ入力で呼んでも 2 回目の計算・転送を省く。
 */
public final class WebLive2dCore {

    private WebLive2dCore() { }

    /** 評価済み 1 フレームの全 Drawable スナップショット（フラット配列）。 */
    public static final class EvalResult {
        public final int drawableCount;
        /** 1 Drawable あたり 7 ints: [textureIndex, renderOrder, flags, blendMode, maskCount, vertCount, indexCount] */
        public final int[] drawableInts;
        /** 1 Drawable あたり 4 floats: [opacity, mulR, mulG, mulB] */
        public final float[] drawableFloats;
        public final int[] allMasks;
        public final float[] allPositions;
        public final float[] allUvs;
        public final int[] allIndices;

        EvalResult(int drawableCount, int[] drawableInts, float[] drawableFloats,
                   int[] allMasks, float[] allPositions, float[] allUvs, int[] allIndices) {
            this.drawableCount = drawableCount;
            this.drawableInts = drawableInts;
            this.drawableFloats = drawableFloats;
            this.allMasks = allMasks;
            this.allPositions = allPositions;
            this.allUvs = allUvs;
            this.allIndices = allIndices;
        }
    }

    /** 1 エントリメモ化付きのモデルハンドル。 */
    public static final class Handle {
        public final int id;
        private int[] lastParamIdx;
        private float[] lastParamVal;
        private int[] lastPartIdx;
        private float[] lastPartVal;
        private EvalResult lastResult;

        Handle(int id) {
            this.id = id;
        }

        public EvalResult evaluate(int[] paramIdx, float[] paramVal, int[] partIdx, float[] partVal) {
            if (lastResult != null
                    && Arrays.equals(lastParamIdx, paramIdx)
                    && Arrays.equals(lastParamVal, paramVal)
                    && Arrays.equals(lastPartIdx, partIdx)
                    && Arrays.equals(lastPartVal, partVal)) {
                return lastResult;
            }
            jsEvaluate(id, paramIdx, paramVal, partIdx, partVal);
            int dCount = jsDrawableCount(id);
            int[] dInts = jsDrawableInts(id);
            float[] dFloats = jsDrawableFloats(id);
            int[] masks = jsAllMasks(id);
            float[] pos = jsAllPositions(id);
            float[] uvs = jsAllUvs(id);
            int[] idx = jsAllIndices(id);
            EvalResult res = new EvalResult(dCount, dInts, dFloats, masks, pos, uvs, idx);
            this.lastParamIdx = paramIdx.clone();
            this.lastParamVal = paramVal.clone();
            this.lastPartIdx = partIdx.clone();
            this.lastPartVal = partVal.clone();
            this.lastResult = res;
            return res;
        }
    }

    /** .moc3 バイト列からモデルを構築する。失敗時は null（理由は lastError()）。 */
    public static Handle load(byte[] mocBytes) {
        if (!jsHasCore()) {
            setLastError("window.Live2DCubismCore が読み込まれていません（live2dcubismcore.min.js を index.html に配置してください）");
            return null;
        }
        int id = jsLoadModel(mocBytes);
        if (id <= 0) {
            return null;
        }
        return new Handle(id);
    }

    public static String lastError() {
        String s = jsLastError();
        return s == null ? "" : s;
    }

    public static int coreVersion() { return jsCoreVersion(); }
    public static float[] canvasInfo(Handle h) { return jsCanvasInfo(h.id); }
    public static int paramCount(Handle h) { return jsParamCount(h.id); }
    public static String paramId(Handle h, int i) { return jsParamId(h.id, i); }
    public static float[] paramBounds(Handle h) { return jsParamBounds(h.id); }
    public static int partCount(Handle h) { return jsPartCount(h.id); }
    public static String partId(Handle h, int i) { return jsPartId(h.id, i); }
    public static int drawableCount(Handle h) { return jsDrawableCount(h.id); }
    public static String drawableId(Handle h, int i) { return jsDrawableId(h.id, i); }

    @JSBody(script = "return typeof window !== 'undefined' && typeof window.Live2DCubismCore !== 'undefined';")
    private static native boolean jsHasCore();

    @JSBody(params = {"msg"}, script = "window.__fgeLive2dErr = msg;")
    private static native void setLastError(String msg);

    @JSBody(script = "return window.__fgeLive2dErr || '';")
    private static native String jsLastError();

    @JSBody(script = "return (window.Live2DCubismCore && window.Live2DCubismCore.Version) ? window.Live2DCubismCore.Version.csmGetVersion() : 0;")
    private static native int jsCoreVersion();

    @JSBody(params = {"mocBytes"}, script =
            "try {"
          + "  var C = window.Live2DCubismCore;"
          + "  var n = mocBytes.length;"
          + "  var buf = new ArrayBuffer(n);"
          + "  var u8 = new Uint8Array(buf);"
          + "  for (var i = 0; i < n; i++) u8[i] = mocBytes[i] & 255;"
          + "  var moc = C.Moc.fromArrayBuffer(buf);"
          + "  if (!moc) { window.__fgeLive2dErr = 'Live2DCubismCore.Moc.fromArrayBuffer failed'; return 0; }"
          + "  var model = C.Model.fromMoc(moc);"
          + "  if (!model) { moc._release(); window.__fgeLive2dErr = 'Live2DCubismCore.Model.fromMoc failed'; return 0; }"
          + "  var defParams = new Float32Array(model.parameters.defaultValues);"
          + "  var defParts = new Float32Array(model.parts.opacities);"
          + "  window.__fgeLive2dModels = window.__fgeLive2dModels || [];"
          + "  window.__fgeLive2dModels.push({ moc: moc, model: model, defParams: defParams, defParts: defParts });"
          + "  window.__fgeLive2dErr = '';"
          + "  return window.__fgeLive2dModels.length;"
          + "} catch (e) {"
          + "  window.__fgeLive2dErr = String(e);"
          + "  return 0;"
          + "}")
    private static native int jsLoadModel(byte[] mocBytes);

    @JSBody(params = {"id"}, script =
            "var ci = window.__fgeLive2dModels[id - 1].model.canvasinfo;"
          + "return [ci.CanvasWidth, ci.CanvasHeight, ci.CanvasOriginX, ci.CanvasOriginY, ci.PixelsPerUnit];")
    private static native float[] jsCanvasInfo(int id);

    @JSBody(params = {"id"}, script = "return window.__fgeLive2dModels[id - 1].model.parameters.count;")
    private static native int jsParamCount(int id);

    @JSBody(params = {"id", "i"}, script = "return window.__fgeLive2dModels[id - 1].model.parameters.ids[i] || '';")
    private static native String jsParamId(int id, int i);

    @JSBody(params = {"id"}, script =
            "var p = window.__fgeLive2dModels[id - 1].model.parameters;"
          + "var n = p.count; var out = new Float32Array(n * 3);"
          + "for (var i = 0; i < n; i++) {"
          + "  out[i * 3] = p.minimumValues[i];"
          + "  out[i * 3 + 1] = p.maximumValues[i];"
          + "  out[i * 3 + 2] = p.defaultValues[i];"
          + "}"
          + "return out;")
    private static native float[] jsParamBounds(int id);

    @JSBody(params = {"id"}, script = "return window.__fgeLive2dModels[id - 1].model.parts.count;")
    private static native int jsPartCount(int id);

    @JSBody(params = {"id", "i"}, script = "return window.__fgeLive2dModels[id - 1].model.parts.ids[i] || '';")
    private static native String jsPartId(int id, int i);

    @JSBody(params = {"id"}, script = "return window.__fgeLive2dModels[id - 1].model.drawables.count;")
    private static native int jsDrawableCount(int id);

    @JSBody(params = {"id", "i"}, script = "return window.__fgeLive2dModels[id - 1].model.drawables.ids[i] || '';")
    private static native String jsDrawableId(int id, int i);

    @JSBody(params = {"id", "paramIdx", "paramVal", "partIdx", "partVal"}, script =
            "var entry = window.__fgeLive2dModels[id - 1];"
          + "var m = entry.model;"
          + "m.parameters.values.set(entry.defParams);"
          + "m.parts.opacities.set(entry.defParts);"
          + "var pn = paramIdx.length; var pCount = m.parameters.count;"
          + "for (var i = 0; i < pn; i++) {"
          + "  var idx = paramIdx[i];"
          + "  if (idx >= 0 && idx < pCount) m.parameters.values[idx] = paramVal[i];"
          + "}"
          + "var qn = partIdx.length; var qCount = m.parts.count;"
          + "for (var j = 0; j < qn; j++) {"
          + "  var pidx = partIdx[j];"
          + "  if (pidx >= 0 && pidx < qCount) m.parts.opacities[pidx] = partVal[j];"
          + "}"
          + "m.update();")
    private static native void jsEvaluate(int id, int[] paramIdx, float[] paramVal, int[] partIdx, float[] partVal);

    @JSBody(params = {"id"}, script =
            "var C = window.Live2DCubismCore.Utils;"
          + "var m = window.__fgeLive2dModels[id - 1].model;"
          + "var d = m.drawables; var n = d.count;"
          + "var orders = m.getRenderOrders ? m.getRenderOrders() : d.drawOrders;"
          + "var out = new Int32Array(n * 7);"
          + "for (var i = 0; i < n; i++) {"
          + "  var cf = d.constantFlags[i];"
          + "  var df = d.dynamicFlags[i];"
          + "  var flags = (C.hasIsVisibleBit(df) ? 1 : 0)"
          + "            | (C.hasIsDoubleSidedBit(cf) ? 2 : 0)"
          + "            | (C.hasIsInvertedMaskBit(cf) ? 4 : 0);"
          + "  var blend = C.hasBlendAdditiveBit(cf) ? 1 : (C.hasBlendMultiplicativeBit(cf) ? 2 : 0);"
          + "  var o = i * 7;"
          + "  out[o] = d.textureIndices[i];"
          + "  out[o + 1] = orders[i];"
          + "  out[o + 2] = flags;"
          + "  out[o + 3] = blend;"
          + "  out[o + 4] = d.maskCounts[i];"
          + "  out[o + 5] = d.vertexCounts[i];"
          + "  out[o + 6] = d.indexCounts[i];"
          + "}"
          + "return out;")
    private static native int[] jsDrawableInts(int id);

    @JSBody(params = {"id"}, script =
            "var d = window.__fgeLive2dModels[id - 1].model.drawables; var n = d.count;"
          + "var mc = d.multiplyColors;"
          + "var out = new Float32Array(n * 4);"
          + "for (var i = 0; i < n; i++) {"
          + "  var o = i * 4;"
          + "  out[o] = d.opacities[i];"
          + "  out[o + 1] = mc ? mc[o] : 1.0;"
          + "  out[o + 2] = mc ? mc[o + 1] : 1.0;"
          + "  out[o + 3] = mc ? mc[o + 2] : 1.0;"
          + "}"
          + "return out;")
    private static native float[] jsDrawableFloats(int id);

    @JSBody(params = {"id"}, script =
            "var d = window.__fgeLive2dModels[id - 1].model.drawables; var n = d.count;"
          + "var total = 0; for (var i = 0; i < n; i++) total += d.maskCounts[i];"
          + "var out = new Int32Array(total); var pos = 0;"
          + "for (var i = 0; i < n; i++) {"
          + "  var mc = d.maskCounts[i];"
          + "  if (mc > 0) { out.set(d.masks[i].subarray(0, mc), pos); pos += mc; }"
          + "}"
          + "return out;")
    private static native int[] jsAllMasks(int id);

    @JSBody(params = {"id"}, script =
            "var d = window.__fgeLive2dModels[id - 1].model.drawables; var n = d.count;"
          + "var total = 0; for (var i = 0; i < n; i++) total += d.vertexCounts[i] * 2;"
          + "var out = new Float32Array(total); var pos = 0;"
          + "for (var i = 0; i < n; i++) {"
          + "  var len = d.vertexCounts[i] * 2;"
          + "  if (len > 0) { out.set(d.vertexPositions[i].subarray(0, len), pos); pos += len; }"
          + "}"
          + "return out;")
    private static native float[] jsAllPositions(int id);

    @JSBody(params = {"id"}, script =
            "var d = window.__fgeLive2dModels[id - 1].model.drawables; var n = d.count;"
          + "var total = 0; for (var i = 0; i < n; i++) total += d.vertexCounts[i] * 2;"
          + "var out = new Float32Array(total); var pos = 0;"
          + "for (var i = 0; i < n; i++) {"
          + "  var len = d.vertexCounts[i] * 2;"
          + "  if (len > 0) { out.set(d.vertexUvs[i].subarray(0, len), pos); pos += len; }"
          + "}"
          + "return out;")
    private static native float[] jsAllUvs(int id);

    @JSBody(params = {"id"}, script =
            "var d = window.__fgeLive2dModels[id - 1].model.drawables; var n = d.count;"
          + "var total = 0; for (var i = 0; i < n; i++) total += d.indexCounts[i];"
          + "var out = new Int32Array(total); var pos = 0;"
          + "for (var i = 0; i < n; i++) {"
          + "  var ic = d.indexCounts[i];"
          + "  if (ic > 0) {"
          + "    var src = d.indices[i];"
          + "    for (var j = 0; j < ic; j++) out[pos++] = src[j];"
          + "  }"
          + "}"
          + "return out;")
    private static native int[] jsAllIndices(int id);
}
