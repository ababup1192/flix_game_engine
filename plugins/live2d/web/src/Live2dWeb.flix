// Live2dWeb — ブラウザ（TeaVM Wasm）環境向けの Live2dCore エフェクトハンドラ。
// window.Live2DCubismCore（live2dcubismcore.min.js）を fge.live2d.web.WebLive2dCore 経由で呼び出す。

pub mod Live2dWeb {
    import java.util.Objects
    import fge.live2d.web.WebLive2dCore
    import fge.live2d.web.{WebLive2dCore$EvalResult => WebEvalResult}
    import fge.live2d.web.{WebLive2dCore$Handle => WebHandle}

    /// ブラウザ上で Live2dCore エフェクトを処理するハンドラ。
    pub def runWeb(f: Unit -> a \ ef): a \ (ef - Live2dCore) + IO =
        run f() with handler Live2dCore {
            def loadEvaluator(mocBytes, k) =
                k(loadOne(mocBytes))
        }

    def loadOne(mocBytes: Vector[Int8]): Result[String, Live2dCore.Evaluator] \ IO =
        let arr = Vector.toArray(Global, mocBytes);
        let h: WebHandle = WebLive2dCore.load(arr);
        if (Objects.isNull(h)) {
            Err("Live2D Web Core の読み込みに失敗: ${WebLive2dCore.lastError()}")
        } else {
            let meta = buildMeta(h);
            // WebLive2dCore.Handle#evaluate は 1 エントリメモ化＆毎回全パラメータリセットで決定的。
            let evalFn = input -> unsafe IO { evaluateHandle(h, input) };
            Ok(Live2dCore.makeEvaluator(meta, evalFn))
        }

    def buildMeta(h: WebHandle): Live2dCore.ModelMeta \ IO =
        let ci = WebLive2dCore.canvasInfo(h);
        let canvas: Live2dCore.CanvasInfo = {
            width = Float32.toFloat64(Array.get(0, ci)),
            height = Float32.toFloat64(Array.get(1, ci)),
            originX = Float32.toFloat64(Array.get(2, ci)),
            originY = Float32.toFloat64(Array.get(3, ci)),
            pixelsPerUnit = Float32.toFloat64(Array.get(4, ci))
        };
        let pCount = WebLive2dCore.paramCount(h);
        let bounds = WebLive2dCore.paramBounds(h);
        let params = Vector.init(i -> {
            index = i,
            id = WebLive2dCore.paramId(h, i),
            minValue = Float32.toFloat64(Array.get(i * 3, bounds)),
            maxValue = Float32.toFloat64(Array.get(i * 3 + 1, bounds)),
            defaultValue = Float32.toFloat64(Array.get(i * 3 + 2, bounds))
        }, pCount);
        let partIds = Vector.init(i -> WebLive2dCore.partId(h, i), WebLive2dCore.partCount(h));
        let drawableIds = Vector.init(i -> WebLive2dCore.drawableId(h, i), WebLive2dCore.drawableCount(h));
        {
            coreVersion = WebLive2dCore.coreVersion(),
            canvas = canvas,
            parameters = params,
            partIds = partIds,
            drawableIds = drawableIds
        }

    def evaluateHandle(h: WebHandle, input: Live2dCore.EvalInput): Vector[Live2dCore.Drawable] \ IO =
        let pLen = Vector.length(input#params);
        let pIdx = Array.repeat(Global, pLen, 0);
        let pVal = Array.repeat(Global, pLen, 0.0f32);
        fillPairs(input#params, pIdx, pVal, 0, pLen);

        let qLen = Vector.length(input#partOpacities);
        let qIdx = Array.repeat(Global, qLen, 0);
        let qVal = Array.repeat(Global, qLen, 0.0f32);
        fillPairs(input#partOpacities, qIdx, qVal, 0, qLen);

        let res: WebEvalResult = h.evaluate(pIdx, pVal, qIdx, qVal);
        unpackDrawables(res)

    def fillPairs(src: Vector[(Int32, Float64)], idxArr: Array[Int32, Global], valArr: Array[Float32, Global],
                  i: Int32, len: Int32): Unit \ IO =
        if (i >= len) ()
        else {
            let (k, v) = Vector.get(i, src);
            Array.put(k, i, idxArr);
            let fv = Option.getWithDefault(0.0f32, Float64.tryToFloat32(v));
            Array.put(fv, i, valArr);
            fillPairs(src, idxArr, valArr, i + 1, len)
        }

    def unpackDrawables(res: WebEvalResult): Vector[Live2dCore.Drawable] \ IO =
        let n = res.drawableCount;
        let dInts = res.drawableInts;
        let dFloats = res.drawableFloats;
        let allMasks = res.allMasks;
        let allPos = res.allPositions;
        let allUvs = res.allUvs;
        let allIdx = res.allIndices;
        let out = Array.empty(Global, n);
        unpackLoop(out, dInts, dFloats, allMasks, allPos, allUvs, allIdx, 0, n, 0, 0, 0);
        Array.toVector(out)

    def unpackLoop(out: Array[Live2dCore.Drawable, Global],
                   dInts: Array[Int32, Global], dFloats: Array[Float32, Global],
                   allMasks: Array[Int32, Global], allPos: Array[Float32, Global],
                   allUvs: Array[Float32, Global], allIdx: Array[Int32, Global],
                   i: Int32, n: Int32, maskOff: Int32, vertOff: Int32, idxOff: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            let io = i * 7;
            let fo = i * 4;
            let texIdx = Array.get(io, dInts);
            let order = Array.get(io + 1, dInts);
            let flags = Array.get(io + 2, dInts);
            let blendCode = Array.get(io + 3, dInts);
            let maskCount = Array.get(io + 4, dInts);
            let vertCount = Array.get(io + 5, dInts);
            let idxCount = Array.get(io + 6, dInts);

            let isVisible = Int32.bitwiseAnd(flags, 1) != 0;
            let isDoubleSided = Int32.bitwiseAnd(flags, 2) != 0;
            let maskMode = if (Int32.bitwiseAnd(flags, 4) != 0) Live2dCore.MaskMode.Inverted else Live2dCore.MaskMode.Normal;
            let blend = match blendCode {
                case 1 => Live2dCore.BlendMode.Add
                case 2 => Live2dCore.BlendMode.Multiply
                case _ => Live2dCore.BlendMode.Normal
            };

            let masks = sliceInt(allMasks, maskOff, maskCount);
            let (vx, vy) = sliceXY(allPos, vertOff * 2, vertCount);
            let (ux, uy) = sliceXY(allUvs, vertOff * 2, vertCount);
            let indices = sliceInt(allIdx, idxOff, idxCount);

            let d: Live2dCore.Drawable = {
                index = i,
                textureIndex = texIdx,
                renderOrder = order,
                isVisible = isVisible,
                isDoubleSided = isDoubleSided,
                maskMode = maskMode,
                blend = blend,
                opacity = Float32.toFloat64(Array.get(fo, dFloats)),
                multiplyR = Float32.toFloat64(Array.get(fo + 1, dFloats)),
                multiplyG = Float32.toFloat64(Array.get(fo + 2, dFloats)),
                multiplyB = Float32.toFloat64(Array.get(fo + 3, dFloats)),
                maskIndices = masks,
                vertexX = vx,
                vertexY = vy,
                uvX = ux,
                uvY = uy,
                indices = indices
            };
            Array.put(d, i, out);
            unpackLoop(out, dInts, dFloats, allMasks, allPos, allUvs, allIdx,
                       i + 1, n, maskOff + maskCount, vertOff + vertCount, idxOff + idxCount)
        }

    def sliceInt(src: Array[Int32, Global], off: Int32, len: Int32): Vector[Int32] \ IO =
        if (len <= 0) Vector#{}
        else {
            let a = Array.repeat(Global, len, 0);
            sliceIntLoop(src, a, off, 0, len);
            Array.toVector(a)
        }

    def sliceIntLoop(src: Array[Int32, Global], dst: Array[Int32, Global], off: Int32, j: Int32, len: Int32): Unit \ IO =
        if (j >= len) ()
        else {
            Array.put(Array.get(off + j, src), j, dst);
            sliceIntLoop(src, dst, off, j + 1, len)
        }

    def sliceXY(src: Array[Float32, Global], off: Int32, len: Int32): (Vector[Float64], Vector[Float64]) \ IO =
        if (len <= 0) (Vector#{}, Vector#{})
        else {
            let ax = Array.repeat(Global, len, 0.0);
            let ay = Array.repeat(Global, len, 0.0);
            sliceXYLoop(src, ax, ay, off, 0, len);
            (Array.toVector(ax), Array.toVector(ay))
        }

    def sliceXYLoop(src: Array[Float32, Global], ax: Array[Float64, Global], ay: Array[Float64, Global],
                    off: Int32, j: Int32, len: Int32): Unit \ IO =
        if (j >= len) ()
        else {
            let p = off + j * 2;
            Array.put(Float32.toFloat64(Array.get(p, src)), j, ax);
            Array.put(Float32.toFloat64(Array.get(p + 1, src)), j, ay);
            sliceXYLoop(src, ax, ay, off, j + 1, len)
        }
}
