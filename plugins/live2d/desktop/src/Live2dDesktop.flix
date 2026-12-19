// Live2dDesktop — Desktop (JVM) 向けの Live2dCore handler。
// 薄い --release 17 ブリッジ（fge.live2d.Live2dNativeBridge）経由で JDK 22+ FFM 実装をロードし、
// ハンドラのスコープ終了時に生成済み全ハンドルの Arena を一括 close する。

pub mod Live2dDesktop {
    import java.util.Objects
    import fge.live2d.Live2dNativeBridge
    import fge.live2d.Live2dNativeBridge$LoadResult
    import fge.live2d.Live2dEvaluatorHandle
    import fge.live2d.Live2dMetaData
    import fge.live2d.Live2dDrawableData

    /// libPath に置かれた libLive2DCubismCore（.dylib / .dll / .so）で Live2dCore を受ける。
    pub def runDesktop(libPath: String, f: Unit -> a \ ef): a \ (ef - Live2dCore) + IO =
        region rc {
            let handles = MutList.empty(rc);
            let result = run f() with handler Live2dCore {
                def loadEvaluator(mocBytes, k) = {
                    let res = loadOne(rc, handles, libPath, mocBytes);
                    k(res)
                }
            };
            MutList.forEach(h -> h.close(), handles);
            result
        }

    def loadOne(rc: Region[r], handles: MutList[Live2dEvaluatorHandle, r],
                libPath: String, mocBytes: Vector[Int8]): Result[String, Live2dCore.Evaluator] \ IO + r =
        let byteArr = Vector.toArray(rc, mocBytes);
        let lr = Live2dNativeBridge.loadDesktop(libPath, byteArr);
        let err = lr.error;
        if (not Objects.isNull(err)) {
            Err("${err}\n  次: Cubism SDK for Native (https://www.live2d.com/sdk/download/native/) を取得し、plugins/live2d/setup-sdk.sh <ゲームフォルダ> で ${libPath} を配置してください。")
        } else {
            let h = lr.handle;
            MutList.push(h, handles);
            let meta = convertMeta(h.getMeta());
            let evalFn = input -> unsafe IO { evaluateHandle(h, input) };
            Ok(Live2dCore.makeEvaluator(meta, evalFn))
        }

    def convertMeta(m: Live2dMetaData): Live2dCore.ModelMeta \ IO =
        let pIds = Array.toVector(m.parameterIds);
        let pMins = Array.toVector(m.parameterMinValues);
        let pMaxs = Array.toVector(m.parameterMaxValues);
        let pDefs = Array.toVector(m.parameterDefaultValues);
        let pCount = Vector.length(pIds);
        let params = Vector.init(i -> {
            index = i,
            id = Vector.get(i, pIds),
            minValue = Vector.get(i, pMins),
            maxValue = Vector.get(i, pMaxs),
            defaultValue = Vector.get(i, pDefs)
        }, pCount);
        {
            coreVersion = m.coreVersion,
            canvas = {
                width = m.canvasWidth,
                height = m.canvasHeight,
                originX = m.canvasOriginX,
                originY = m.canvasOriginY,
                pixelsPerUnit = m.pixelsPerUnit
            },
            parameters = params,
            partIds = Array.toVector(m.partIds),
            drawableIds = Array.toVector(m.drawableIds)
        }

    def evaluateHandle(h: Live2dEvaluatorHandle, input: Live2dCore.EvalInput): Vector[Live2dCore.Drawable] \ IO =
        region rc {
            let pCount = Vector.length(input#params);
            let pIdx = Array.init(rc, i -> fst(Vector.get(i, input#params)), pCount);
            let pVal = Array.init(rc, i -> snd(Vector.get(i, input#params)), pCount);
            let ptCount = Vector.length(input#partOpacities);
            let ptIdx = Array.init(rc, i -> fst(Vector.get(i, input#partOpacities)), ptCount);
            let ptVal = Array.init(rc, i -> snd(Vector.get(i, input#partOpacities)), ptCount);
            let arr = h.evaluate(pIdx, pVal, ptIdx, ptVal);
            let vec = Array.toVector(arr);
            Vector.map(convertDrawable, vec)
        }

    def convertDrawable(d: Live2dDrawableData): Live2dCore.Drawable \ IO =
        let cf = d.constantFlags;
        let df = d.dynamicFlags;
        let blend =
            if (Int32.bitwiseAnd(cf, 1) != 0) Live2dCore.BlendMode.Add
            else if (Int32.bitwiseAnd(cf, 2) != 0) Live2dCore.BlendMode.Multiply
            else Live2dCore.BlendMode.Normal;
        let isDoubleSided = Int32.bitwiseAnd(cf, 4) != 0;
        let maskMode =
            if (Int32.bitwiseAnd(cf, 8) != 0) Live2dCore.MaskMode.Inverted
            else Live2dCore.MaskMode.Normal;
        let isVisible = Int32.bitwiseAnd(df, 1) != 0 and d.opacity > 0.0;
        {
            index = d.index,
            textureIndex = d.textureIndex,
            renderOrder = d.renderOrder,
            isVisible = isVisible,
            isDoubleSided = isDoubleSided,
            maskMode = maskMode,
            blend = blend,
            opacity = d.opacity,
            multiplyR = d.multiplyR,
            multiplyG = d.multiplyG,
            multiplyB = d.multiplyB,
            maskIndices = Array.toVector(d.maskIndices),
            vertexX = Array.toVector(d.vertexX),
            vertexY = Array.toVector(d.vertexY),
            uvX = Array.toVector(d.uvX),
            uvY = Array.toVector(d.uvY),
            indices = Array.toVector(d.indices)
        }
}
