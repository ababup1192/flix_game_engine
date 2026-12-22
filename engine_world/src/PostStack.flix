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
    /// gain・contrast・saturation を毎フレーム動かすときは withParamsColorGrade で渡す。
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
    /// 長さの単位は 場面の unitsPerMeter）。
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
    /// 長さはどれも Scene3d の場面の長さ（m で考えるなら 場面の unitsPerMeter の倍率を掛ける）。
    /// 3D の場面の奥行きの絵から積むので、View の絵に 3D の場面が無ければ掛からない（Issue.NoScene3d）。View の中の 2D の絵は、その下の 3D の奥行きで霧が掛かる（字の窓は HUD に置く）。
    /// 毎コマ動かしてよいのは color・density・heightFalloff・startDistance・maxOpacity・noise.amount・lightGlow・sunScatter・skyAffect（Param で渡る）。
    /// noise.size を動かす・sunScatter が 0 とそれ以外の間を行き来する・skyAffect が 1 とそれ以外の間を行き来すると描き手が program を作り直す。
    /// 灯りは目に近い 8 つまで（Scene3d の pointLights から）。半透明の物は奥行きの絵に入らないので、その奥の面の霧が掛かる。
    pub type alias HeightFog = { color = Color, density = Float64, baseHeight = Float64, heightFalloff = Float64, startDistance = Float64,
                                 maxOpacity = Float64, noise = Option[FogNoise], lightGlow = Float64, sunScatter = Float64, skyAffect = Float64 }

    /// 光量グリッド。線形フィルタの 2D テクスチャに Y の各層を縦に並べる。
    /// 幅は cells.x、高さは cells.z × cells.y。RGB は光量、A は光の通りやすさ。
    pub type alias LightGrid = { texture = String, cells = {x = Int32, y = Int32, z = Int32},
        min = Vec3.Vec3, max = Vec3.Vec3, strength = Float64, distance = Float64 }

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
    // WhyNot: 組んだ Spec を中に持たない — Stack は withPostStack の関数が毎コマ返す値で、同じ Stack を使い回すゲームでも build が毎コマ Spec を組む。
    // 描き手は Spec を中身で比べ、形が同じ間は program を作り直さない。毎コマ動かしたい数（露出・強さ・Physical のピント）は Param で渡して形を保つ。
    // 中身の比べの重さ（wasm の CPU）は測っていない。重ければ App の側で構造の鍵で引く控えを持つ。
    enum StackData {
        case StackData(Fields)
    }

    /// 後がけの値の束（Godot の Environment・Unity の Volume のように、効果ごとの欄を持つ値 1 つ）。
    pub type alias Stack = StackData

    /// カメラの再投影。previous はジッター前の前フレームのカメラ（初回・カット・リサイズ時は None）。
    /// pixels は描画先の実寸、frame は描画ごとの連番。historyWeight は TAA の履歴比率、shutter は露光時間 / フレーム間隔。
    /// protectNear より手前は追走対象などのため履歴とブラーを切る（場面の長さの単位）。
    pub type alias Temporal = { previous = Option[Camera3d.Camera3d], frame = Int32, pixels = Vec2.Vec2,
                                historyWeight = Float64, shutter = Float64, protectNear = Float64 }

    /// Stack の設定。time は秒。設定の変更は Stack に with* を適用する。
    pub type alias Fields = { screenSpaceGi = Float64, taa = Option[(Float64, Float64)], temporal = Option[Temporal], exposure = Float64, viewTransform = ViewTransform, bloom = Option[Bloom], colorGrade = Option[ColorGrade],
                              vignette = Option[Vignette], depthOfField = Option[DepthOfField], fxaa = Bool, custom = List[CustomPass],
                              quality = Quality, msaa = Msaa, debugView = DebugView, background = Option[Color],
                              distortion = Option[Distortion], time = Float64, heightFog = Option[HeightFog], lightGrid = Option[LightGrid], sunShafts = Bool, crt = Option[Crt],
                              ambientOcclusion = Option[AmbientOcclusion], customParams = Map[String, Float64] }

    /// 画面内の深度と色から拡散反射を 1 回計算する。強さ 0 で無効、上限 2。単一の全画面 Native 3D 用。
    pub def withScreenSpaceGi(strength: Float64, s: Stack): Stack =
        mapFields(f -> { screenSpaceGi = Num.clamp(0.0, 2.0, strength) | f }, s)

    /// App の描画ごとに直前のカメラから TAA を掛ける。weight は履歴の割合、protectNear は履歴を使わない手前の距離。
    /// カット・リサイズ後は履歴を使わない。withTemporal とは後に指定した方が有効。
    pub def withTaa(weight: Float64, protectNear: Float64, s: Stack): Stack =
        let auto = if (weight > 0.0) Some((Float64.min(0.98, weight), Float64.max(0.0, protectNear))) else None;
        mapFields(f -> { taa = auto, temporal = None | f }, s)

    /// 全画面の Native 3D 場面 1 枚に TAA とカメラモーションブラーを指定する。各強度 0 で個別に無効。
    pub def withTemporal(t: Temporal, s: Stack): Stack =
        let clamped = { historyWeight = Float64.min(0.98,Float64.max(0.0,t#historyWeight)),
                        shutter = Float64.min(1.0,Float64.max(0.0,t#shutter)), protectNear = Float64.max(0.0,t#protectNear) | t };
        let active = (clamped#historyWeight > 0.0 or clamped#shutter > 0.0) and t#pixels#x > 0.0 and t#pixels#y > 0.0;
        mapFields(f -> { taa = None, temporal = if (active) Some(clamped) else None | f }, s)

    /// 設定をまとめて読む。例は fieldsOf(stack)#bloom。元の Stack は変わらない。
    pub def fieldsOf(s: Stack): Fields = match s { case StackData.StackData(f) => f }

    def neutralFields(): Fields =
        { screenSpaceGi = 0.0, taa = None, temporal = None, exposure = 0.0, viewTransform = ViewTransform.Standard, bloom = None, colorGrade = None, vignette = None,
          depthOfField = None, fxaa = false, custom = Nil, quality = Quality.Auto, msaa = Msaa.Off, debugView = DebugView.Final,
          background = None, distortion = None, time = 0.0, heightFog = None, lightGrid = None, sunShafts = false, crt = None, ambientOcclusion = None, customParams = Map.empty() }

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

    /// 高さの霧に光量を加える。不正な寸法や空のテクスチャ名では通常の霧に戻る。
    pub def withLightGrid(grid: Option[LightGrid], s: Stack): Stack =
        let valid = Option.filter(g -> g#texture != "" and g#cells#x > 0 and g#cells#y > 0 and g#cells#z > 0
            and g#min#x < g#max#x and g#min#y < g#max#y and g#min#z < g#max#z and g#strength > 0.0 and g#distance > 0.0, grid);
        mapFields(f -> {lightGrid = valid | f}, s)

    /// 高さの霧の sunScatter が正のとき、画面内の太陽に向かって深度を 12 回読み、空の見える割合で光の筋を足す。
    /// 既定は無効。画面外の遮蔽物は扱わない。切り替えるとシェーダを作り直す。
    pub def withSunShafts(enabled: Bool, s: Stack): Stack = mapFields(f -> { sunShafts = enabled | f }, s)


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

    // ── 毎コマ差し込む数（App.withPostStackParams） ──

    /// 毎コマ動かしてよい数だけの束（Stack の同じ欄を上書きする。言わない欄は Stack の値のまま）。
    /// 描き手の program を作り直す欄（noiseSize・mask・Const に書き込まれる欄）は入れない — 型で毎コマ動かせない。
    /// 歪みの strength も入れない（0 と 0 でない値の間で Pass が増減し、骨組みが替わる）。
    enum ParamsData {
        case ParamsData(ParamsRec)
    }

    type alias ParamsRec = { grade = Option[{ gain = Color, contrast = Float64, saturation = Float64 }], time = Option[Float64], exposure = Option[Float64], bloomStrength = Option[Float64], vignetteStrength = Option[Float64],
                             focusDistance = Option[Float64], fStop = Option[Float64], floats = Map[String, Float64] }

    pub type alias PostParams = ParamsData

    /// 何も上書きしない束（Stack の値のまま）。
    pub def noParams(): PostParams =
        ParamsData.ParamsData({ grade = None, time = None, exposure = None, bloomStrength = None, vignetteStrength = None, focusDistance = None, fStop = None, floats = Map.empty() })

    /// Stack の colorGrade がある場面で gain・contrast・saturation を上書きする。
    /// 初回から毎フレーム渡す。値だけの変化なら同じシェーダーを使う。
    pub def withParamsColorGrade(gain: Color, contrast: Float64, saturation: Float64, p: PostParams): PostParams =
        mapParams(r -> { grade = Some({ gain = gain, contrast = contrast, saturation = saturation }) | r }, p)

    def hasGradeParams(p: PostParams): Bool =
        let ParamsData.ParamsData(r) = p;
        Option.nonEmpty(r#grade)

    def mapParams(f: ParamsRec -> ParamsRec, p: PostParams): PostParams =
        match p { case ParamsData.ParamsData(r) => ParamsData.ParamsData(f(r)) }

    /// 時間で動く後がけ（歪みと霧のむら）の時刻（Stack の withTime と同じ）。
    pub def withParamsTime(t: Clock.Time[c], p: PostParams): PostParams = mapParams(r -> { time = Some(Clock.secondsOf(t)) | r }, p)

    /// 露出（stop の数。Stack の withExposure と同じ）。
    pub def withParamsExposure(stops: Float64, p: PostParams): PostParams = mapParams(r -> { exposure = Some(stops) | r }, p)

    /// ブルームの強さ（Stack にブルームがある時だけ効く）。
    pub def withParamsBloomStrength(s: Float64, p: PostParams): PostParams = mapParams(r -> { bloomStrength = Some(s) | r }, p)

    /// ビネットの強さ（Stack にビネットがある時だけ効く）。
    pub def withParamsVignetteStrength(s: Float64, p: PostParams): PostParams = mapParams(r -> { vignetteStrength = Some(s) | r }, p)

    /// ピントの奥行き（Stack の奥行きのぼかしがある時だけ効く。Physical は m・DepthBand は場面の長さ）。
    pub def withParamsFocusDistance(d: Float64, p: PostParams): PostParams = mapParams(r -> { focusDistance = Some(d) | r }, p)

    /// Physical の F 値（0 以下にするとぼかさない）。
    pub def withParamsFStop(n: Float64, p: PostParams): PostParams = mapParams(r -> { fStop = Some(n) | r }, p)

    /// 自分の CustomPass が ShaderDoc.Field.Param で読む任意の浮動小数パラメータを 1 つ差し込む。
    /// 名前は全カスタムパスで共有され、ps_ で始まる名前は予約済みとして弾かれる（ShaderDoc.paramNameOk に従う）。
    pub def withParamsFloat(name: String, value: Float64, p: PostParams): PostParams =
        mapParams(r -> { floats = Map.insert(name, value, r#floats) | r }, p)

    /// 自分の CustomPass が ShaderDoc.Field.Param で読む任意の浮動小数パラメータをまとめて差し込む（同名は m が優先）。
    pub def withParamsFloats(m: Map[String, Float64], p: PostParams): PostParams =
        mapParams(r -> { floats = Map.union(m, r#floats) | r }, p)

    /// 上書きを Stack の欄へ差した物（形は変わらない — 効果の有る無しは Stack のまま）。
    def applyParams(p: PostParams, f: Fields): Fields =
        let ParamsData.ParamsData(r) = p;
        let withOr = (o: Option[Float64], base: Float64) -> Option.getWithDefault(base, o);
        let dof = f#depthOfField |> Option.map(d -> match d {
            case DepthOfField.Physical(c)  => DepthOfField.Physical({ focusDistance = withOr(r#focusDistance, c#focusDistance), fStop = withOr(r#fStop, c#fStop) })
            case DepthOfField.DepthBand(b) => DepthOfField.DepthBand({ focusDistance = withOr(r#focusDistance, b#focusDistance) | b })
        });
        let grade = match (f#colorGrade, r#grade) {
            case (Some(c), Some(g)) => Some({ gain = g#gain, contrast = g#contrast, saturation = g#saturation | c })
            case _ => f#colorGrade
        };
        { colorGrade = grade, time = withOr(r#time, f#time), exposure = withOr(r#exposure, f#exposure),
          bloom = f#bloom |> Option.map(b -> { strength = withOr(r#bloomStrength, b#strength) | b }),
          vignette = f#vignette |> Option.map(v -> { strength = withOr(r#vignetteStrength, v#strength) | v }),
          depthOfField = dof, customParams = Map.union(r#floats, f#customParams) | f }

    // ── 骨組みの控え（App が LoopState で持ち回す） ──

    /// 前のコマに組んだ手順の骨組み（Spec の面・Pass の並び）。Stack の同じ参照・画面の大きさ・場面から決まる形が同じ間は、次のコマが組み直さず使い回す。
    enum SkeletonData {
        case SkeletonData(PostStack.Internal.Passes.Skel)
    }

    pub type alias Skeleton = SkeletonData

    /// 組んだ答え + 次のコマへ持ち回す骨組み。
    pub type alias Reused = { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[Issue], skeleton = Skeleton }

    /// build の、前のコマの骨組み prev を使い回す形（App.withPostStack と withPostStackParams の道）。
    /// stack は resolveQuality の前の値（参照で同じかを見る）・params は毎コマ差し込む数。答えは build(input, resolveQuality(sizeClass, stack の上書き後)) と同じ。
    pub def buildReusing(prev: Option[Skeleton], sizeClass: Display.SizeClass, input: BuildInput, stack: Stack, params: PostParams): Reused =
        buildReusingAt(prev, sizeClass, input#size, input, stack, params)

    /// buildReusing に物理画素数を渡す形。TAA のサブピクセル移動量に使う。
    pub def buildReusingAt(prev: Option[Skeleton], sizeClass: Display.SizeClass, pixels: Vec2.Vec2, input: BuildInput, stack: Stack, params: PostParams): Reused =
        let r = PostStack.Internal.Passes.buildReusing(pixels, prev |> Option.map(s -> match s { case SkeletonData.SkeletonData(k) => k }), sizeClass, input, stack, params);
        { plan = r#plan, present = r#present, issues = r#issues, skeleton = SkeletonData.SkeletonData(r#skel) }

    /// a と b が同じ骨組みの面を持つか（次のコマが組み直さず使い回したか。テストと診断の口）。
    pub def isSameSkeleton(a: Skeleton, b: Skeleton): Bool = match (a, b) {
        case (SkeletonData.SkeletonData(x), SkeletonData.SkeletonData(y)) => PostStack.Internal.Passes.isSameBare(x, y)
    }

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
