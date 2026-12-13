// PostStack — 画面全体の後がけ（奥行きのぼかし・ブルーム・色の仕上げ・ビネット・露出・トーンマップ・FXAA）を値の束 1 つで言う口
// （Unity の Post-processing Stack・Godot の Environment・Bevy の camera の Bloom / Tonemapping と同じ役目）。
// ゲームは「どの効果をどの値で」を言い、順・Pass・描き先の大きさと形式・Spec はここが決める。中身は Render.Pass と ShaderDoc の面に展開する純粋な関数で、
// 描き手（GL・WebGPU・CPU）は触らない。式の部品（トーンマップの曲線・FXAA・luma）が要る時だけ PostProcess を使う。
//
// 掛かる順（Blender の Color Management の順。霧と歪みはその前で、場面の絵そのものを描き替える）: 高さの霧 → 画面の歪み → 奥行きのぼかし → ブルーム → 色の仕上げ → ビネット → 露出 → view transform → FXAA → CRT のにじみ。
// Standard と KhronosNeutral は場面の値を線形へ戻してから掛ける（Blender と同じ線形の値の上の式。曲線の門は engine_world/test の TestPostStackBlender）。
// 掛ける範囲は View が返す絵の全部（App.withPostStack）。HUD（App.withHudView）とデバッグの重ねには掛からない —
// トーンマップもぼかしも掛けたくない UI（会話の窓・メニュー・字幕）は HUD に置く。
//
// 使い方: 読み込みの時に 1 回 Stack を作って Resources に置く（`PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withExposure(-0.3)`、
// Doc から読むなら `PostStack.loadOr(PostStack.preset(PostStack.Preset.Neutral), "assets/post.json")`・schema は engine の docs/post.schema.json）。
// `App.withPostStackParams(Resources.read((res, _) -> res#post), w -> PostStack.noParams() |> PostStack.withParamsTime(w#now))` — 毎コマ動かす数は PostParams だけで渡す。
// 毎コマ新しい Stack を返す `App.withPostStack` は手順（Pass の並びと Spec）も毎コマ組み直す。
// App を通さない描き方（自前の Pass の並び・描き出し）は build が計画と画面へ置く面を返す。
pub mod PostStack {

    use Util.Json.JsonError

    // ── 効果ごとの欄 ──

    /// ブルーム（明るい所をにじませて足す）。threshold = にじみ始める明るさ（1 を超える所が光る所）・smoothness = threshold から
    /// にじみ切るまでの幅・size = にじみの広さ（0..0.2。大きいほど縮めた深い段を多く混ぜて遠くまで薄く広がる。0.05 で URP の scatter 0.75 と同じ）・
    /// strength = 足す強さ・source = 明るい所を取る元（既定 Luminance）。
    pub type alias Bloom = { threshold = Float64, smoothness = Float64, size = Float64, strength = Float64, source = BloomSource }

    /// ブルームの明るい所を取る元。Luminance = 場面の明るさを threshold と smoothness で切る・
    /// Pass = 名前の Pass（ゲームが withPassPlan で足した物か BeforeBloom の自分の Pass）の色をそのまま使う（threshold と smoothness は効かない）。
    /// 光る物だけを描いた Pass を指せば、場面の明るさと関係なく決めた物だけがにじむ。明るさは strength で決める。
    /// 指した名前の Pass が無い時、ブルームは黒を読んで効かない。PostStack は知らせない（今まで宣言されていた名前なら Render.PassPlanIssue.ReadsUndeclaredTarget が知らせる）。
    // WhyNot: Eq と ToString を derive しない — payload が record の enum は derive できない。
    pub enum BloomSource {
        case Luminance
        case Pass({ name = String })
    }

    instance Eq[BloomSource] {
        pub def eq(a: BloomSource, b: BloomSource): Bool = match (a, b) {
            case (BloomSource.Luminance, BloomSource.Luminance) => true
            case (BloomSource.Pass(x), BloomSource.Pass(y))     => x#name == y#name
            case _                                              => false
        }
    }

    instance ToString[BloomSource] {
        pub def toString(s: BloomSource): String = match s {
            case BloomSource.Luminance => "Luminance"
            case BloomSource.Pass(p)   => "Pass(${p#name})"
        }
    }

    /// 画面の縁を暗くする。画面の真ん中 center（0..1）から inner〜outer の距離（縦横比を直し、高さ = 1）で、1 から 1 − strength へ落ちる。
    pub type alias Vignette = { strength = Float64, inner = Float64, outer = Float64, center = Vec2.Vec2 }

    /// 色の仕上げ（Blender の compositor の Color Balance（Lift / Gamma / Gain）と Hue/Saturation/Value の Saturation の式を写した物。Blender の絵とは未比較）。
    /// どれも 1 が「何もしない」。lift は暗い所・gamma は中間・gain は明るい所を色ごとに持ち上げる。saturation は掛け算（0 = 灰色）。
    /// temperature = 色温度（Unity の White Balance の Temperature と同じ向きと範囲 −100..100。正で暖色・負で寒色。0 = 何もしない）・
    /// contrast = コントラスト（Unity の Color Adjustments の Contrast と同じ −100..100。中間の灰 0.18 を軸に明るさの比を広げる・縮める。0 = 何もしない・−100 で灰一色）。
    /// 掛ける順は Unity と同じ: temperature → contrast → lift / gamma / gain → saturation。
    /// 線形の値を前提にした式なので、AcesNarkowicz（画面の値のまま掛ける互換の道）と組むと Blender の式とは意味がずれる。
    /// 毎コマ動かしてよいのは saturation と temperature（Param で渡る）。contrast を動かすと描き手が program を作り直す。
    pub type alias ColorGrade = { lift = Color, gamma = Color, gain = Color, saturation = Float64, temperature = Float64, contrast = Float64 }

    /// 曲線（View Transform）。名前と曲線は Blender の Color Management に合わせる。Standard と KhronosNeutral は、場面の値を読む所で
    /// 線形へ戻し（描き手の Pass は画面の値を持つ）、ブルーム・色の仕上げ・ビネット・露出を線形の値に掛けてから曲線と sRGB の曲線で表示の値にする
    /// （Standard = 曲線なしで 1 で切る・KhronosNeutral = Khronos PBR Neutral・AgX = AgX の Base）。
    /// AcesNarkowicz は今までのゲームの見え方との互換で、画面の値のまま掛ける（Narkowicz 2015 の ACES の近似を whitePoint で 1 にそろえ、曲線の後に
    /// 0..1 の色の彩度を saturationAfter だけ足す。0 = そのまま。Blender に無い曲線）。
    pub enum ViewTransform {
        case Standard
        case KhronosNeutral
        /// AgX（Look は Base だけ）。Blender の AgX と同じ考え方の式（Rec.2020 で色を少し内へ寄せ、明るさを log2 で 16.5 stop に詰め、
        /// S 字の曲線を掛けてから外へ戻す）を自前で組んだ物。Blender の絵との近さは engine_world/test の TestPostStackBlender。
        case AgX
        case AcesNarkowicz({ whitePoint = Float64, saturationAfter = Float64 })
    }

    /// 奥行きのぼかし。ぼかしに使う奥行きの絵は、View が返す絵の中の 3D の場面から PostStack が作る（ゲームが場面を 2 回組まない）。
    /// Physical = カメラのぼけ（Blender の Camera → Depth of Field。focusDistance は m・fStop は F 値・センサーの高さ 24 mm・
    /// 長さの単位は Scene3d.withUnitsPerMeter）。
    /// DepthBand = ピントの奥行き focusDistance（場面の長さ）を中心に ±range の帯を見て、帯の中の割合 band までくっきり・
    /// band + soft でぼかし切る（模型を近くから撮ったような見え方）。blur はぼかしの半径（画面の高さ = 1）。
    /// 奥行きは目からの距離（カメラの向きの奥行きではない）。毎コマ動かしてよいのは Physical の focusDistance と fStop（Param で渡る）と
    /// DepthBand の focusDistance（奥行きの絵の切り出し）。DepthBand の band・soft・blur を毎コマ動かすと描き手が program を作り直す。
    pub enum DepthOfField {
        case Physical({ focusDistance = Float64, fStop = Float64 })
        case DepthBand({ focusDistance = Float64, range = Float64, band = Float64, soft = Float64, blur = Float64 })
    }

    /// 重さと細かさの段。読む点の数と描き先の大きさだけを変え、値の意味は変えない。
    /// Auto = 画面の区分から（スマホは Low・ほかは Medium。画面なしの描き出しは Medium）。Fixed は縮みと読む点の数を言い切る形（bloomScale = 明るい所の縮み・blurTaps = 奥行きのぼかしの点の数）。
    pub enum Quality {
        case Auto
        case Low
        case Medium
        case High
        case Fixed({ bloomScale = Float64, blurTaps = Int32 })
    }

    /// 画面の歪み（Distortion）を掛ける範囲。
    /// Full = 画面全体・BottomBand = 画面の上から top（0..1）で 0、top + soft で 1（下ほど強い。地面から立つ陽炎）・
    /// Texture = 名前の絵（project.json の絵か Pass）の r（0..1）を重みにする（画面いっぱいに引き伸ばして読む。無い名前は 0 で歪まない）。
    pub enum DistortionMask {
        case Full
        case BottomBand({ top = Float64, soft = Float64 })
        case Texture(String)
    }

    /// 画面の歪み（熱のゆらぎ・水の中・魔法）。時間で流れる揺らぎの模様（向きと長さの違う波を重ねた物）で、場面の絵を読む位置をずらす。
    /// Unreal・Unity HDRP の Distortion（屈折で読む位置をずらす物）と同じ系統で、Unity の Lens Distortion（樽型の歪み）とは別物。
    /// strength = ずらす最大の量（design の px・x と y 別）・noiseSize = 揺らぎの粒の大きさ（design の px・一番長い波の半分の長さ）・
    /// speed = 模様が流れる速さ（design の px / 秒・y は下が +。陽炎は上へ流すので負）・mask = 掛ける範囲。
    /// 流れの時刻は withTime で渡す（渡さなければ 0 で止まった模様）。
    /// 毎コマ動かしてよいのは strength と時刻（Param で渡る）。noiseSize・mask を毎コマ動かすと描き手が program を作り直す。
    /// noiseSize ≤ 0 か strength が x・y とも 0 なら Pass を足さない（無いのと同じ絵）。
    pub type alias Distortion = { strength = Vec2.Vec2, noiseSize = Float64, speed = Vec2.Vec2, mask = DistortionMask }

    /// CRT のにじみ（ブラウン管にコンポジット映像で映した見え方）。仕上がりの絵の一番後に掛ける（PS1 風の色の丸めとディザの網目が横に溶けて中間色に見える）。
    /// compositeBlur = 横だけのぼかしの半径（design の px。1〜2 でコンポジットの帯域の狭さ。縦はにじませない）・
    /// scanlines = 走査線の濃さ（0..1。design の画素の行の境目を 1 − scanlines まで暗くする。窓が design の 2 倍以上の時だけ見える）・
    /// chromaBleed = 色の信号だけを足す横のにじみ（design の px。明るさは compositeBlur のまま、色だけ compositeBlur + chromaBleed の半径で広げる）。
    /// どれも 0 以下なら Pass を足さない（無いのと同じ絵）。
    pub type alias Crt = { compositeBlur = Float64, scanlines = Float64, chromaBleed = Float64 }

    /// 霧のむら（ゆっくり流れる濃い所と薄い所）。size = むらの大きさ（場面の長さ）・amount = 濃さを揺らす割合（0..1）・
    /// speed = 流れる速さ（場面の長さ / 秒・x と z）。
    pub type alias FogNoise = { size = Float64, amount = Float64, speed = Vec2.Vec2 }

    /// 高さの霧（地面の近くほど濃く、遠いほど濃くなる霧）。Unreal の Exponential Height Fog と同じ式で、名前もそろえた。
    /// color = 霧の色（sRGB の 0..1）・density = 高さ baseHeight での濃さ（場面の長さ 1 あたり）・heightFalloff = 高さが 1 上がるごとに濃さが e^−heightFalloff 倍になる量・
    /// startDistance = 目からこの距離までは霧を積まない・maxOpacity = 霧の濃さの上限（0..1。1 で遠くは霧の色だけになる）・noise = むら（None で無し）・
    /// lightGlow = 点光源のまわりの霧が明るくなる強さ（0 で無し。街灯のにじみ）・
    /// sunScatter = 太陽（Scene3d の directionalLight）の方を見る画素ほど霧を太陽の色で明るくする強さ（Godot の fog_sun_scatter。0 で無し。太陽の色だけを読み、intensity は読まない）・
    /// skyAffect = 何も描かれない空の画素に掛ける霧の割合（Godot の fog_sky_affect。1 = 地面と同じく camera の far まで積む・0 = 空には掛けない）。
    /// 長さはどれも Scene3d の場面の長さ（m で考えるなら Scene3d.withUnitsPerMeter の倍率を掛ける）。
    /// 3D の場面の奥行きの絵から積むので、View の絵に 3D の場面が無ければ掛からない（Issue.NoScene3d）。View の中の 2D の絵は、その下の 3D の奥行きで霧が掛かる（字の窓は HUD に置く）。
    /// 毎コマ動かしてよいのは color・density・heightFalloff・startDistance・maxOpacity・noise.amount・lightGlow・sunScatter・skyAffect（Param で渡る）。
    /// noise.size を動かす・sunScatter が 0 とそれ以外の間を行き来する・skyAffect が 1 とそれ以外の間を行き来すると描き手が program を作り直す。
    /// 灯りは目に近い 8 つまで（Scene3d の pointLights から）。半透明の物は奥行きの絵に入らないので、その奥の面の霧が掛かる。
    pub type alias HeightFog = { color = Color, density = Float64, baseHeight = Float64, heightFalloff = Float64, startDistance = Float64,
                                 maxOpacity = Float64, noise = Option[FogNoise], lightGlow = Float64, sunScatter = Float64, skyAffect = Float64 }

    /// 画面の上の SSAO（家具の足元・部屋の隅・物の接する所を暗くする）。値は ScreenEffects3d.AmbientOcclusion（半径と thickness は m）。
    /// 3D の場面の奥行きの絵（R32Float の Pass）から 3D の描き手が mask を作り、環境の光（ambient・hemisphere・lightmap の光）に掛ける。
    /// View の絵の一番大きい 3D の場面 1 つにだけ掛かる（2 つ以上なら Issue.SeveralScenes）。半透明の物には掛からない。
    /// 半径・強さを毎コマ動かしてよい（uniform で渡る）。taps と scale を動かすと mask の描き先を作り直す。
    pub type alias AmbientOcclusion = ScreenEffects3d.AmbientOcclusion

    /// 場面の Pass の縁のならし（MSAA）。WebGPU は 1 か 4 しか持たない。
    pub enum Msaa with Eq, ToString {
        case Off
        case X4
    }

    /// 自分の Spec を挟む所。BeforeBloom = 場面の Pass の値（描き手が書いた画面の値・1 を超える）を読んで同じ形の値を書く（線形へ戻すのはこの後）・
    /// AfterViewTransform = 表示の値（0..1）を読んで書く。
    pub enum CustomAt with Eq, ToString {
        case BeforeBloom
        case AfterViewTransform
    }

    /// 自分の Spec の読む物の宣言（SceneDepth があれば PostStack が奥行きの絵の Pass を足す）。名前は sceneName()・depthName()・postName() か Pass の名前で読む。
    pub enum Read with Eq, ToString {
        case SceneColor
        case SceneDepth
        case Pass(String)
    }

    /// 自分の Spec の Pass 1 枚。name は Pass の名前（ps_ で始めない）・scale は描き先の倍率（窓の画素 = 1）。
    /// BeforeBloom の Pass が並ぶと、後の効果は最後の Pass の絵を場面として読む。AfterViewTransform の Pass も同じで、画面へは最後の Pass を置く。
    pub type alias CustomPass = { name = String, at = CustomAt, spec = ShaderDoc.Spec, reads = List[Read], scale = Float64 }

    /// 途中の絵を画面へ出す（make render で 1 枚見る用）。Final = 仕上がり・Scene = 露出と曲線の前の場面の値・Bloom = ブルームの絵・Depth = 奥行きの絵・
    /// AmbientOcclusion = SSAO の mask（灰色。白 = 暗くしない）。
    pub enum DebugView with Eq, ToString {
        case Final
        case Scene
        case Bloom
        case Depth
        case AmbientOcclusion
    }

    /// 見た目の名前から引く出発点（docs/art-ref/visual-dict/reference-3d.md の行の名前と同じ）。値は PostStack.preset。
    pub enum Preset with Eq, ToString {
        case Neutral
        case DuskOutdoor
        case NightOutdoor
        case SunnyCity
        case EveningBeach
        case Cave
        case NightCorridor
        case TorchRoom
    }

    /// 組み方の問題（build が返す。実機は 1 回だけ知らせ、描き出しの lint は止める）。
    pub enum Issue with Eq, ToString {
        /// 奥行きのぼかしがあるのに、View が返す絵に 3D の場面が無い（ぼかしは掛けない）。
        case NoScene3d
        /// 3D の場面が 2 つ以上ある（奥行きの絵は一番大きい場面から作る）。payload は場面の数。
        case SeveralScenes(Int32)
        /// 自分の Spec の Pass の名前が ps_ で始まる（PostStack の Pass と混ざるので描かない）。
        case ReservedPassName(String)
        /// SSAO があるのに、奥行きを描く一番大きい場面が Resolution.Design（画面の上の技は Native の場面だけに掛かる・掛けずに描く）。
        case AmbientOcclusionNeedsNative
        /// 毎コマ渡すカスタム Param の名前が ps_ で始まる（PostStack の予約領域なので渡さない）。
        case ReservedParamName(String)
        /// 毎コマ渡すカスタム Param の名前が ShaderDoc.paramNameOk を満たさない（渡さない）。
        case InvalidParamName(String)
    }

    // ── 効果ごとの既定値（`{ strength = 0.9 | PostStack.bloom() }` の形で替える。post.json で効果の欄を書いた時の出発点も同じ値） ──

    /// threshold 1・smoothness 0.5・size 0.04・strength 0.6 のブルーム。
    pub def bloom(): Bloom = { threshold = 1.0, smoothness = 0.5, size = 0.04, strength = 0.6, source = BloomSource.Luminance }

    /// strength 0.3・inner 0.35・outer 1.05・画面の真ん中のビネット。
    pub def vignette(): Vignette = { strength = 0.3, inner = 0.35, outer = 1.05, center = { x = 0.5, y = 0.5 } }

    /// 何もしない色の仕上げ（lift・gamma・gain・saturation がどれも 1・temperature と contrast が 0）。
    pub def colorGrade(): ColorGrade =
        { lift = Color.rgb(1.0, 1.0, 1.0), gamma = Color.rgb(1.0, 1.0, 1.0), gain = Color.rgb(1.0, 1.0, 1.0), saturation = 1.0, temperature = 0.0, contrast = 0.0 }

    /// 画面全体を上へ流れる揺らぎで歪める（strength (2, 1)・noiseSize 24・speed (0, −20)・mask Full）。
    pub def distortion(): Distortion = { strength = { x = 2.0, y = 1.0 }, noiseSize = 24.0, speed = { x = 0.0, y = -20.0 }, mask = DistortionMask.Full }

    /// compositeBlur 1・走査線と色のにじみ無しの CRT のにじみ。
    pub def crt(): Crt = { compositeBlur = 1.0, scanlines = 0.0, chromaBleed = 0.0 }

    /// size 8・amount 0.4・speed (0.5, 0.2) の霧のむら。
    pub def fogNoise(): FogNoise = { size = 8.0, amount = 0.4, speed = { x = 0.5, y = 0.2 } }

    /// 半径 1 m・強さ 2・曲線 1.5・12 点の SSAO（ScreenEffects3d.ambientOcclusion）。
    pub def ambientOcclusion(): AmbientOcclusion = ScreenEffects3d.ambientOcclusion()

    /// 青みの灰色・density 0.02・heightFalloff 0.2・むらと灯りのにじみと太陽の散らし無し・空にも地面と同じに掛かる高さの霧。
    pub def heightFog(): HeightFog =
        { color = Color.rgb(0.62, 0.66, 0.74), density = 0.02, baseHeight = 0.0, heightFalloff = 0.2, startDistance = 0.0, maxOpacity = 1.0,
          noise = None, lightGlow = 0.0, sunScatter = 0.0, skyAffect = 1.0 }

    // ── 値の束 ──

    /// 全部の欄。外から作らせない（preset から始めて with* で替える・load で Doc から読む）。
    // WhyNot: Stack は設定だけを持つ。同じ設定でも描画サイズや深度の入力で使うシェーダーが変わる。
    enum StackData {
        case StackData(Fields)
    }

    /// 後がけの値の束（Godot の Environment・Unity の Volume のように、効果ごとの欄を持つ値 1 つ）。
    pub type alias Stack = StackData

    /// Auto は App が描画ごとに進める。Index はカット内の連番（0 でリセット）。External は独自の描画先で build を使う場合。
    pub enum TemporalFrame {
        case Auto
        case Index(Int32)
        case External({ previous = Option[Camera3d.Camera3d], frame = Int32, pixels = Vec2.Vec2 })
    }

    /// historyWeight は TAA の履歴比率、shutter は露光時間 / フレーム間隔。protectNear より手前は履歴とブラーを切る。
    pub type alias Temporal = { frame = TemporalFrame, historyWeight = Float64, shutter = Float64, protectNear = Float64 }

    /// TAA を有効にし、履歴と描画サイズを App に任せる。ブラーも使うときは shutter を設定する。
    pub def temporal(): Temporal =
        { frame = TemporalFrame.Auto, historyWeight = 0.8, shutter = 0.0, protectNear = 0.0 }

    /// Stack の設定。time は秒。設定の変更は Stack に with* を適用する。
    pub type alias Fields = { temporal = Option[Temporal], exposure = Float64, viewTransform = ViewTransform, bloom = Option[Bloom], colorGrade = Option[ColorGrade],
                              vignette = Option[Vignette], depthOfField = Option[DepthOfField], fxaa = Bool, custom = List[CustomPass],
                              quality = Quality, msaa = Msaa, debugView = DebugView, background = Option[Color],
                              distortion = Option[Distortion], time = Float64, heightFog = Option[HeightFog], crt = Option[Crt],
                              ambientOcclusion = Option[AmbientOcclusion], customParams = Map[String, Float64] }

    /// 全画面の Native 3D 場面 1 枚に TAA とカメラモーションブラーを指定する。各強度 0 で個別に無効。
    pub def withTemporal(t: Temporal, s: Stack): Stack =
        let clamped = { historyWeight = Float64.min(0.98,Float64.max(0.0,t#historyWeight)),
                        shutter = Float64.min(1.0,Float64.max(0.0,t#shutter)), protectNear = Float64.max(0.0,t#protectNear) | t };
        let active = clamped#historyWeight > 0.0 or clamped#shutter > 0.0;
        mapFields(f -> { temporal = if (active) Some(clamped) else None | f }, s)

    /// 設定をまとめて読む。例は fieldsOf(stack)#bloom。元の Stack は変わらない。
    pub def fieldsOf(s: Stack): Fields = match s {
        case StackData.StackData(f) => f
    }

    def neutralFields(): Fields =
        { temporal = None, exposure = 0.0, viewTransform = ViewTransform.Standard, bloom = None, colorGrade = None, vignette = None,
          depthOfField = None, fxaa = false, custom = Nil, quality = Quality.Auto, msaa = Msaa.Off, debugView = DebugView.Final,
          background = None, distortion = None, time = 0.0, heightFog = None, crt = None, ambientOcclusion = None, customParams = Map.empty() }

    def presetVignette(strength: Float64): Option[Vignette] = Some({ strength = strength, inner = 0.35, outer = 1.05, center = { x = 0.5, y = 0.5 } })

    /// 見た目の名前の出発点。Neutral は「Standard・露出 0・ほかは無し」。
    /// 曲線は AgX（Blender の既定の view transform）。露出・ブルーム・ビネット・彩度は reference-3d.md の場面の行の値を、線形の値に掛ける前提で置いた物
    /// （画面の値のまま掛けていた頃の露出 −0.6 の打ち消しは要らない）。人の目で Blender の絵と並べて決め直す前の値。
    pub def preset(p: Preset): Stack =
        let n = neutralFields();
        let agx = (exposure: Float64) -> { exposure = exposure, viewTransform = ViewTransform.AgX, fxaa = true | n };
        let presetBloom = (threshold, smoothness, size, strength) -> Some({ threshold = threshold, smoothness = smoothness, size = size, strength = strength, source = BloomSource.Luminance });
        let saturated = (k: Float64) -> Some({ saturation = k | colorGrade() });
        StackData.StackData(match p {
            case Preset.Neutral       => n
            case Preset.DuskOutdoor   => { bloom = presetBloom(0.95, 0.7, 0.045, 0.9), vignette = presetVignette(0.34) | agx(0.0) }
            case Preset.NightOutdoor  => { bloom = presetBloom(0.9, 0.7, 0.045, 0.95), vignette = presetVignette(0.42) | agx(-0.15) }
            case Preset.SunnyCity     => { bloom = presetBloom(1.0, 0.6, 0.03, 0.25), vignette = presetVignette(0.18), colorGrade = saturated(1.12) | agx(0.0) }
            case Preset.EveningBeach  => { bloom = presetBloom(0.85, 0.5, 0.05, 0.6), vignette = presetVignette(0.25) | agx(0.0) }
            case Preset.Cave          => { bloom = presetBloom(0.9, 0.6, 0.035, 0.45), vignette = presetVignette(0.45), colorGrade = saturated(1.18) | agx(0.1) }
            case Preset.NightCorridor => { bloom = presetBloom(2.0, 0.6, 0.04, 0.4), vignette = presetVignette(0.35) | agx(-0.3) }
            case Preset.TorchRoom     => { bloom = presetBloom(1.0, 0.6, 0.05, 0.8), vignette = presetVignette(0.45), colorGrade = saturated(1.1) | agx(0.0) }
        })

    /// preset の全部（宣言の順）。
    pub def presets(): List[Preset] =
        Preset.Neutral :: Preset.DuskOutdoor :: Preset.NightOutdoor :: Preset.SunnyCity :: Preset.EveningBeach
            :: Preset.Cave :: Preset.NightCorridor :: Preset.TorchRoom :: Nil

    def mapFields(f: Fields -> Fields, s: Stack): Stack = StackData.StackData(f(fieldsOf(s)))

    /// 露出（stop の数。線形の値に 2^stops を掛ける。Blender の Color Management → Exposure）。ブルームと色の仕上げの後に掛かる。
    pub def withExposure(stops: Float64, s: Stack): Stack = mapFields(f -> { exposure = stops | f }, s)

    pub def withViewTransform(v: ViewTransform, s: Stack): Stack = mapFields(f -> { viewTransform = v | f }, s)

    /// None で外す（with* はどれも効果の欄を丸ごと替える。Doc の上書きは欄ごとに混ぜる — load の doc）。
    pub def withBloom(b: Option[Bloom], s: Stack): Stack = mapFields(f -> { bloom = b | f }, s)

    pub def withColorGrade(c: Option[ColorGrade], s: Stack): Stack = mapFields(f -> { colorGrade = c | f }, s)

    pub def withVignette(v: Option[Vignette], s: Stack): Stack = mapFields(f -> { vignette = v | f }, s)

    pub def withDepthOfField(d: Option[DepthOfField], s: Stack): Stack = mapFields(f -> { depthOfField = d | f }, s)

    pub def withFxaa(on: Bool, s: Stack): Stack = mapFields(f -> { fxaa = on | f }, s)

    /// 自分の Spec の Pass の列（前の列を丸ごと替える）。
    pub def withCustom(c: List[CustomPass], s: Stack): Stack = mapFields(f -> { custom = c | f }, s)

    pub def withQuality(q: Quality, s: Stack): Stack = mapFields(f -> { quality = q | f }, s)

    pub def withMsaa(m: Msaa, s: Stack): Stack = mapFields(f -> { msaa = m | f }, s)

    pub def withDebugView(v: DebugView, s: Stack): Stack = mapFields(f -> { debugView = v | f }, s)

    /// 場面の Pass を消す色（View が描かない所の色。App.withPostStack の道で使う・build は BuildInput#clear）。
    /// 言わなければ画面の地の色（実機は project.json の clearColor）。
    pub def withBackground(c: Color, s: Stack): Stack = mapFields(f -> { background = Some(c) | f }, s)

    pub def withDistortion(d: Option[Distortion], s: Stack): Stack = mapFields(f -> { distortion = d | f }, s)

    pub def withHeightFog(h: Option[HeightFog], s: Stack): Stack = mapFields(f -> { heightFog = h | f }, s)

    pub def withCrt(c: Option[Crt], s: Stack): Stack = mapFields(f -> { crt = c | f }, s)
    /// 画面の上の SSAO（None で外す。`PostStack.withAmbientOcclusion(Some({ radius = 0.5 | PostStack.ambientOcclusion() }), s)`）。
    pub def withAmbientOcclusion(a: Option[AmbientOcclusion], s: Stack): Stack = mapFields(f -> { ambientOcclusion = a | f }, s)

    /// 時間で動く後がけ（Distortion と HeightFog のむら）の時刻。陽炎と霧は遊びの時計（ポーズで止まる）を渡す。描き出しとテストは決まった時刻を渡す。
    // WhyNot: App が自分の時刻を配らない — App は遊びの時計と実時間のどちらで流すかを知らない（docs/clock.md）。
    pub def withTime(t: Clock.Time[c], s: Stack): Stack = mapFields(f -> { time = Clock.secondsOf(t) | f }, s)

    // ── Pass の名前（自分の Spec が Field.Tex で読む） ──

    /// 場面（View が返す絵）を描いた Pass。BeforeBloom の自分の Spec はこれを読む。
    pub def sceneName(): String = "ps_scene"

    /// 奥行きの絵（DepthBand は ±range の帯を 0..1・Physical は目からの距離を camera の far で割った値。r に入る）。
    pub def depthName(): String = "ps_depth"

    /// 曲線を掛けた後の表示の値の Pass。AfterViewTransform の自分の Spec はこれを読む。
    pub def postName(): String = "ps_post"

    /// PostStack の Pass の名前の頭（ゲームの Pass はこれで始めない）。
    pub def reservedPrefix(): String = "ps_"

    // ── Doc ──

    /// post.json（schema は engine の docs/post.schema.json）を読む。preset が出発点で、書いた欄だけが上書き
    /// （効果の欄は欄ごとに混ぜる・kind を持つ欄は kind が同じ時だけ混ぜ、違えば丸ごと替える・null はその効果を外す）。
    pub def load(path: String): Result[JsonError, Stack] \ Fs.FileRead =
        PostStack.Internal.Doc.load(path)

    /// load の、読めない・壊れている時に fallback で続ける形（1 行知らせる。ファイルが無いのは正常系で黙る）。
    pub def loadOr(fallback: Stack, path: String): Stack \ Fs.FileRead =
        PostStack.Internal.Doc.loadOr(fallback, path)

    /// JSON の字から読む（load の中身・テストと Studio の保存即反映の口）。
    pub def parse(text: String): Result[JsonError, Stack] =
        PostStack.Internal.Doc.parse(text)

    // ── 組む ──

    /// build に渡す物。size = 画面（design）の大きさ・clear = 場面の Pass を消す色・world = 後がけを掛ける絵（View が返す物）。
    pub type alias BuildInput = { size = Vec2.Vec2, clear = Color, world = List[Render.PlacedItem] }

    /// 先に描く Pass の計画・world の代わりに画面へ置く面 1 枚・組み方の問題。
    /// 計画は自分の Pass の計画の後ろに足す（Render.mergePassPlans）。
    pub def build(input: BuildInput, s: Stack): { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[Issue] } =
        PostStack.Internal.Passes.build(input, fieldsOf(s))

    // ── カスタムパスの値 ──

    /// カスタムパスの ShaderDoc.Field.Param に渡す値。後の指定を優先し、ps_ で始まる名前は予約する。
    pub def withCustomParams(values: Map[String, Float64], s: Stack): Stack =
        mapFields(f -> { customParams = Map.union(values, f#customParams) | f }, s)

    /// Auto を画面の区分で決めた Stack（スマホは Low・ほかは Medium）。App.withPostStack は描く前にこれを通す。
    /// Low の SSAO は mask を半分以下の解像度・6 点に抑える（ゲームが書いた値より重くはしない）。
    pub def resolveQuality(sizeClass: Display.SizeClass, s: Stack): Stack =
        let resolved = match fieldsOf(s)#quality {
            case Quality.Auto => withQuality(if (sizeClass == Display.SizeClass.Small) Quality.Low else Quality.Medium, s)
            case _            => s
        };
        match fieldsOf(resolved)#quality {
            case Quality.Low => mapFields(f -> { ambientOcclusion = f#ambientOcclusion |> Option.map(lowAmbientOcclusion) | f }, resolved)
            case _           => resolved
        }

    /// Low の SSAO（mask の倍率を 0.5 以下・点の数を 6 以下に）。
    def lowAmbientOcclusion(a: AmbientOcclusion): AmbientOcclusion =
        { scale = Float64.min(a#scale, 0.5), taps = Int32.min(a#taps, 6) | a }

    /// 問題 1 件の知らせの字。
    pub def issueText(issue: Issue): String = match issue {
        case Issue.NoScene3d          => "奥行きのぼかしがあるのに、View の絵に 3D の場面が無い — ぼかさない"
        case Issue.SeveralScenes(n)   => "3D の場面が ${n} 個ある — 奥行きの絵は一番大きい場面から作る"
        case Issue.ReservedPassName(n) => "自分の Pass '${n}' が ps_ で始まる — 描かない（ps_ は PostStack の Pass）"
        case Issue.AmbientOcclusionNeedsNative => "SSAO は Native の解像度の場面だけに掛かる — 一番大きい場面が Resolution.Design なので掛けない"
        case Issue.ReservedParamName(n) => "カスタム Param '${n}' が ps_ で始まる — 渡さない（ps_ は PostStack の予約領域）"
        case Issue.InvalidParamName(n)  => "カスタム Param '${n}' の名前が ShaderDoc.paramNameOk を満たさない — 渡さない"
    }
}
