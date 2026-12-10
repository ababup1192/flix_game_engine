// Live2dCore — 起動・ロード境界だけで使う Live2D の契約（Pure Flix・Java import ゼロ）。
//
// WhyNot App のループ（addSystem / withView）内で effect を呼ばない:
//   App.launch は純粋な App[w, {}] 専用であり、F8 タイムスクラブや withPipelinedRendering・
//   HeadlessRender と両立させるため、loadEvaluator で「実質ステートレス・決定的な評価器」を受け取り
//   Resources 側で保持する。

pub eff Live2dCore {
    /// .moc3 のバイト列から閉じた評価器を構築する。Core 未配置・非対応環境では Err(理由)。
    def loadEvaluator(mocBytes: Vector[Int8]): Result[String, Live2dCore.Evaluator]
}

pub mod Live2dCore {

    /// Live2D モデルのキャンバス情報（すべて Float64・make lint ONLY=f32 準拠）。
    pub type alias CanvasInfo = {
        width = Float64,
        height = Float64,
        originX = Float64,
        originY = Float64,
        pixelsPerUnit = Float64
    }

    /// 1 パラメータの定義情報。
    pub type alias ParamMeta = {
        index = Int32,
        id = String,
        minValue = Float64,
        maxValue = Float64,
        defaultValue = Float64
    }

    /// モデル全体の不変メタデータ。
    pub type alias ModelMeta = {
        coreVersion = Int32,
        canvas = CanvasInfo,
        parameters = Vector[ParamMeta],
        partIds = Vector[String],
        drawableIds = Vector[String]
    }

    /// Live2D のブレンドモード。
    pub enum BlendMode with Eq, Order, ToString {
        case Normal
        case Add
        case Multiply
    }

    /// Live2D のクリッピングマスクの向き。
    pub enum MaskMode with Eq, Order, ToString {
        case Normal
        case Inverted
    }

    /// 1 ArtMesh の評価済み不変スナップショット。
    pub type alias Drawable = {
        index = Int32,
        textureIndex = Int32,
        renderOrder = Int32,
        isVisible = Bool,
        isDoubleSided = Bool,
        maskMode = MaskMode,
        blend = BlendMode,
        opacity = Float64,
        multiplyR = Float64,
        multiplyG = Float64,
        multiplyB = Float64,
        maskIndices = Vector[Int32],
        vertexX = Vector[Float64],
        vertexY = Vector[Float64],
        uvX = Vector[Float64],
        uvY = Vector[Float64],
        indices = Vector[Int32]
    }

    /// 評価への入力（パラメータ index -> 値、パーツ index -> 不透明度）。
    pub type alias EvalInput = {
        params = Vector[(Int32, Float64)],
        partOpacities = Vector[(Int32, Float64)]
    }

    /// 閉じた Live2D モデル評価器。Resources に保持し、View / PassPlan から純粋に評価できる。
    pub enum Evaluator({
        meta = ModelMeta,
        evalFn = EvalInput -> Vector[Drawable]
    })

    /// モデルの不変メタデータを取り出す。
    pub def metaOf(ev: Evaluator): ModelMeta =
        let Evaluator.Evaluator(r) = ev;
        r#meta

    /// パラメータとパーツ不透明度を反映して Drawable の不変スナップショットを計算する。
    pub def evaluate(ev: Evaluator, input: EvalInput): Vector[Drawable] =
        let Evaluator.Evaluator(r) = ev;
        (r#evalFn)(input)

    /// 内部実装（Desktop / Web / Mock）から評価器を組み立てる口。
    pub def makeEvaluator(meta: ModelMeta, evalFn: EvalInput -> Vector[Drawable]): Evaluator =
        Evaluator.Evaluator({ meta = meta, evalFn = evalFn })

    /// パラメータ ID からインデックスを引くマップを作る。
    pub def paramIndexMap(meta: ModelMeta): Map[String, Int32] =
        Vector.foldLeft((acc, p) -> Map.insert(p#id, p#index, acc), Map.empty(), meta#parameters)

    /// 入力なしの既定値（全パラメータ・パーツがデフォルト）。
    pub def emptyInput(): EvalInput =
        { params = Vector#{}, partOpacities = Vector#{} }

    /// テスト・CI 用のモックハンドラ（Core バイナリ不要）。
    pub def runMock(meta: ModelMeta, evalFn: EvalInput -> Vector[Drawable], f: Unit -> a \ ef): a \ (ef - Live2dCore) =
        run f() with handler Live2dCore {
            def loadEvaluator(_mocBytes, k) = k(Ok(makeEvaluator(meta, evalFn)))
        }
}
