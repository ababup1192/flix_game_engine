// FrameDiagnostics — 1 コマぶんの、描く側の診断（Platform.Diagnostics.consumeDiagnostics が返す）。2D と 3D で共通。
// 描く側（render_gl）が集め、App が 1 コマに 1 回引き取って、ヒッチの記録（App.HitchDetector）と
// ゲーム（App.withDiagnostics → Frame#diagnostics と ViewCtx#diagnostics）へ配る。
// 集めるのは setDiagnosticsEnabled(true) の間だけ。切っている間は数えない（本番の負担を作らない）。
pub mod FrameDiagnostics {

    /// 1 コマの診断。時間はナノ秒。
    /// - submitNs: renderCommands が命令を出し終えるまで（GL はドライバが draw の中で GPU を待つとその時間も入る・WebGPU は命令を積むだけ）
    /// - swapNs: 画面へ出すまで（vsync の待ち・GPU の終わりの待ちもここに出る。WebGPU は present の中の queue.submit と次の絵の待ち）
    ///   GPU を待つ時間が submit と swap のどちらに入るかは描き手で違うので、描き手どうしは submit・swap でなく 1 コマの間隔と GPU の時間で比べる
    /// - shaderBuilds: このコマで作ったシェーダー（名前と理由）
    /// - shaderDeletes: このコマで GPU から消したシェーダーの数
    /// - liveShaders: 起動から作った数 − 消した数（増え続けるなら漏れ）
    /// - drawItems: renderCommands へ渡った sprite・多角形・タイル層の数
    /// - glyphsAdded: フォントのアトラスへ足した字の数
    /// - textureUploads: 画素を上げ直したテクスチャの名前
    /// - gpuNs: GPU がコマの描き先（Pass と画面）を描くのにかけた時間の合計（描き先の間の GPU の空きは含まない）。
    ///   GPU を待たずに読み、測るのも数コマに 1 回なので、最後に読めた値（何コマか前の値）が続けて入る。
    ///   測れない描き手（CPU の描き出し・時間の query を作れない GL・ブラウザ）と、まだ 1 つも結果が出ていない間は None
    /// - gpuPasses: 描き先ごとの GPU の時間（Pass の名前・画面は "screen"。描いた順）。gpuNs と同じコマの値
    /// - draw2dCounts: 2D の draw call の数と、前の draw に続けられなかった理由ごとの数（欄の意味は Draw2dCounts・Draw2dBatchBreaks）。
    ///   3D の場面の中の draw call は含まない（scene3dCounts#drawCalls）
    /// - scene3dCounts: 3D の場面（Render.scene3d）の数。instances = 置いた物・drawn = そのうち描いた物・
    ///   drawCalls = 3D の draw call（影の地図とビルボードを含む）・droppedPointLights / droppedSpotLights = 上限を超えて
    ///   描かなかった光の数（Scene3d.Backend.pickLights が落とした分）。GPU へ上げ直した物と捨てた物の数・3D の描き手の CPU の区間の時間も持つ
    ///   （欄の意味は Scene3dCounts）。3D を描かないコマは 0
    pub type alias Diagnostics = {
        submitNs = Int64,
        swapNs = Int64,
        shaderBuilds = List[ShaderBuild],
        shaderDeletes = Int32,
        liveShaders = Int32,
        drawItems = Int32,
        glyphsAdded = Int32,
        textureUploads = List[String],
        gpuNs = Option[Int64],
        gpuPasses = List[(String, Int64)],
        draw2dCounts = Draw2dCounts,
        scene3dCounts = Scene3dCounts
    }

    /// 2D の draw call の数（Diagnostics#draw2dCounts）。
    /// - drawCalls: GPU へ出した draw call の数（スプライトの run・多角形の run・タイル層・static の範囲・Shader の面。
    ///   mask つきは stencil へ描く分も数える）
    /// - batchBreaks: 前の draw call に続けられなかった理由ごとの数。コマの最初の draw call は数えないので、合計は drawCalls − 1
    pub type alias Draw2dCounts = { drawCalls = Int32, batchBreaks = Draw2dBatchBreaks }

    /// 2D の draw call が前の draw call に続けられなかった理由ごとの数。1 つの draw call につき 1 つだけ数える。
    /// 当てはまる理由が 2 つ以上ある時は、target → kind → texture → blend → clip → mask の順で先に当てはまった 1 つ。
    /// - target: 描き先（Pass か画面）が変わった最初の draw call
    /// - kind: 種類（スプライト・多角形・タイル層・static の範囲・Shader の面・3D の場面）が前と違う。
    ///   タイル層・static の範囲・Shader の面は 1 つで 1 draw call なので、同じ種類が続いてもここに数える
    /// - texture: スプライトの絵（テクスチャ）が前と違う
    /// - blend: blend が前と違う
    /// - clip: 切り抜きの矩形（scissor）が前と違う
    /// - mask: mask つき（stencil へ描く分・mask つきの本体・その次の draw call）
    pub type alias Draw2dBatchBreaks = { target = Int32, kind = Int32, texture = Int32, blend = Int32, clip = Int32, mask = Int32 }

    /// 2D を描かないコマの数（全部 0）。
    pub def emptyDraw2dCounts(): Draw2dCounts =
        { drawCalls = 0, batchBreaks = { target = 0, kind = 0, texture = 0, blend = 0, clip = 0, mask = 0 } }

    /// 2 コマぶんの数を足す。
    pub def addDraw2dCounts(a: Draw2dCounts, b: Draw2dCounts): Draw2dCounts =
        let (x, y) = (a#batchBreaks, b#batchBreaks);
        { drawCalls = a#drawCalls + b#drawCalls,
          batchBreaks = { target = x#target + y#target, kind = x#kind + y#kind, texture = x#texture + y#texture,
                          blend = x#blend + y#blend, clip = x#clip + y#clip, mask = x#mask + y#mask } }

    /// 理由の名前と数（Draw2dBatchBreaks の欄の順）。
    pub def draw2dBreakList(b: Draw2dBatchBreaks): List[(String, Int32)] =
        ("target", b#target) :: ("kind", b#kind) :: ("texture", b#texture) :: ("blend", b#blend) :: ("clip", b#clip) :: ("mask", b#mask) :: Nil

    /// 理由の名前と数（Scene3dBatchBreaks の欄の順）。
    pub def scene3dBreakList(b: Scene3dBatchBreaks): List[(String, Int32)] =
        ("shadowPass", b#shadowPass) :: ("billboard", b#billboard) :: ("sky", b#sky) :: ("transparent", b#transparent) ::
        ("lightmap", b#lightmap) :: ("skinned", b#skinned) :: ("material", b#material) :: ("mesh", b#mesh) :: Nil

    /// 理由ごとの数を 1 行に（0 の理由は出さない・どれも 0 なら "-"）。breaks = draw2dBreakList か scene3dBreakList。
    pub def breaksText(breaks: List[(String, Int32)]): String = nonZeroText(breaks)

    /// 一番多い理由と数（同じ数なら欄の順で先の物・どれも 0 なら None）。
    pub def topBreak(breaks: List[(String, Int32)]): Option[(String, Int32)] =
        breaks |> List.foldLeft((best, p) -> match best {
            case Some(b) if snd(b) >= snd(p) => best
            case _ if snd(p) > 0             => Some(p)
            case _                           => best
        }, None)

    /// 0 でない数だけを "名前 数" で並べる（どれも 0 なら "-"）。
    def nonZeroText(named: List[(String, Int32)]): String =
        let parts = named |> List.filter(p -> snd(p) != 0) |> List.map(p -> "${fst(p)} ${Int32.toString(snd(p))}");
        if (List.isEmpty(parts)) "-" else String.intercalate(" / ", parts)

    /// 3D の場面の数（Diagnostics#scene3dCounts）。
    /// - meshUploads / meshEvictions: 形（Mesh3d）を GPU へ上げた数 / 置き場から捨てた数
    /// - texture3dUploads: 場面の絵（Texture3d）を mip を作って上げた数
    /// - mipCopies: 登録の絵を GPU から読み戻して mip つきの写しを作った数（読み戻しは GPU を待つ）
    /// - materialBuilds: 組んだ材質のプログラム（名前と理由。描き手は Diagnostics#shaderBuilds にも足す）
    /// - jointUploads: 骨の行列を joint texture へ上げた数（3D の場面を準備する 1 回につき 1 回まで）
    /// - targetRebuilds: Design の解像度の描き先と影の地図の描き先を作った数
    /// - cpuPhases: 3D の描き手の CPU の区間ごとの時間（名前, ns）。区間は入れ子を引いた残り（split の時間は draw に入れない）
    /// - batchBreaks: draw call が 1 つにまとまらなかった理由ごとの数（欄の意味は Scene3dBatchBreaks）
    /// - billboardRuns / billboardImages: 場面の pass のビルボードの行の数（来た順で続く同じ絵の板を 1 行 = 1 draw call にまとめた数）/ その行が貼る絵の種類の数。
    ///   行の数が絵の種類の数よりずっと多いなら、違う絵の板が交互に来ている（同じ絵の板を続けて並べると行が減る）
    /// - shadowMapsReused / shadowMapsRedrawn: 影の地図（点光源の atlas は面 1 つ）のうち、staticGroup の物だけを描いた控えを写して使った数 / 控えを描き直した数。
    ///   描き直しが毎コマ続くなら、光の行列が毎コマ変わっている（太陽の向きを毎コマ回す・点光源が動く）
    /// - shadowPasses / shadowPassesSkipped: 点光源の影の面（2d-array の layer 1 枚）のうち、描く pass を積んだ数 / 前のコマと中身が同じなので pass を積まなかった数。
    ///   省いた数が増えないなら、灯りか動く物の値が毎コマ変わっている（骨つきの物・多い MultiMesh が入る面は毎コマ描く）
    /// - bakedSlots / bakedMovingSlots: ベイクした影を読む場面の点光源の枠のうち、ベイクした値で受ける枠の数 / 灯りの範囲にベイクしていない動く物があり、影の地図も読む枠の数（その場面の枠ごとに 1 コマ 1 回）
    /// - remadeMaterials: 前に組んだ材質と同じ木（ShaderDoc の spec・emission）を、新しく作った木で受けた数（毎コマ出るなら材質を毎コマ作り直している・@material-rebuild-hint）
    /// - remadeGroups: 動かない物の集まり（staticGroup）を、items の値は同じまま作り直した数（withoutItems の組が替わった・@static-group-rebuild-hint。withGroupTint の色だけが替わったコマは作り直さないので数えない）
    /// - instanceKinds: instances の内訳（欄の意味は InstanceKinds）
    /// 作る関数は emptyScene3dCounts（`{ instances = 3 | FrameDiagnostics.emptyScene3dCounts() }`）。
    pub type alias Scene3dCounts = {
        instances = Int32, drawn = Int32, drawCalls = Int32, droppedPointLights = Int32, droppedSpotLights = Int32,
        meshUploads = Int32, meshEvictions = Int32, texture3dUploads = Int32, mipCopies = Int32, materialBuilds = List[ShaderBuild],
        jointUploads = Int32, targetRebuilds = Int32, cpuPhases = List[(String, Int64)], batchBreaks = Scene3dBatchBreaks,
        billboardRuns = Int32, billboardImages = Int32, shadowMapsReused = Int32, shadowMapsRedrawn = Int32, shadowPasses = Int32, shadowPassesSkipped = Int32, bakedSlots = Int32, bakedMovingSlots = Int32,
        remadeMaterials = Int32, remadeGroups = Int32, instanceKinds = InstanceKinds
    }

    /// 置いた物（Scene3dCounts#instances）の内訳。足すと instances になる。
    /// - grouped: 集まり（staticGroup）の外していない物のうち、持ち越して描く物（不透明で骨の無い物）
    /// - groupedPerFrame: 集まりの中の半透明と骨つき（持ち越さず毎コマ場面の計画へ通す物。staticGroup に入れても減らない）
    /// - loose: Scene3dCmd#instances の物（withoutItems で集まりから外して instances に置いた物も入る）
    /// - looseBatchable: loose のうち不透明で骨の無い物（staticGroup に入れて減る物）。診断を集めている間だけ数え、切っている間は 0
    /// - multiMesh: MultiMesh の体の数
    pub type alias InstanceKinds = { grouped = Int32, groupedPerFrame = Int32, loose = Int32, looseBatchable = Int32, multiMesh = Int32 }

    /// 内訳が全部 0。
    pub def emptyInstanceKinds(): InstanceKinds =
        { grouped = 0, groupedPerFrame = 0, loose = 0, looseBatchable = 0, multiMesh = 0 }

    /// 2 つの内訳を足す。
    pub def addInstanceKinds(a: InstanceKinds, b: InstanceKinds): InstanceKinds =
        { grouped = a#grouped + b#grouped, groupedPerFrame = a#groupedPerFrame + b#groupedPerFrame, loose = a#loose + b#loose,
          looseBatchable = a#looseBatchable + b#looseBatchable, multiMesh = a#multiMesh + b#multiMesh }

    /// 3D の draw call が分かれた理由ごとの数。3D は batch を鍵でまとめてから描くので、draw call 1 つを 1 つの理由に数える（合計は drawCalls）。
    /// 当てはまる理由が 2 つ以上ある時は、shadowPass → billboard → sky → transparent → lightmap → skinned → material → mesh の順で先に当てはまった 1 つ。
    /// - shadowPass: 影の地図へ描いた draw call
    /// - billboard: ビルボード（来た順で続く同じ絵の板の並びで 1 draw call）
    /// - sky: 空（場面 1 つで 1 draw call）
    /// - transparent: 半透明の材質の物（遠い順に 1 体ずつ）
    /// - lightmap: lightmap つきの材質の物（1 体ずつ）
    /// - skinned: 骨つきの物の batch
    /// - material: 材質のある物の batch のうち、前の batch と材質が違う物（場面の最初の batch も）
    /// - mesh: 材質は前の batch と同じで形が違う batch と、材質の無い物の batch（形ごとに 1 つ）
    pub type alias Scene3dBatchBreaks = { shadowPass = Int32, billboard = Int32, sky = Int32, transparent = Int32,
                                          lightmap = Int32, skinned = Int32, material = Int32, mesh = Int32 }

    /// どの理由も 0。
    pub def emptyScene3dBatchBreaks(): Scene3dBatchBreaks =
        { shadowPass = 0, billboard = 0, sky = 0, transparent = 0, lightmap = 0, skinned = 0, material = 0, mesh = 0 }

    /// 2 コマぶんの理由ごとの数を足す。
    pub def addScene3dBatchBreaks(a: Scene3dBatchBreaks, b: Scene3dBatchBreaks): Scene3dBatchBreaks =
        { shadowPass = a#shadowPass + b#shadowPass, billboard = a#billboard + b#billboard, sky = a#sky + b#sky,
          transparent = a#transparent + b#transparent, lightmap = a#lightmap + b#lightmap, skinned = a#skinned + b#skinned,
          material = a#material + b#material, mesh = a#mesh + b#mesh }

    /// 3D を描かないコマの数（全部 0）。
    pub def emptyScene3dCounts(): Scene3dCounts =
        { instances = 0, drawn = 0, drawCalls = 0, droppedPointLights = 0, droppedSpotLights = 0,
          meshUploads = 0, meshEvictions = 0, texture3dUploads = 0, mipCopies = 0, materialBuilds = Nil,
          jointUploads = 0, targetRebuilds = 0, cpuPhases = Nil, batchBreaks = emptyScene3dBatchBreaks(), billboardRuns = 0, billboardImages = 0,
          shadowMapsReused = 0, shadowMapsRedrawn = 0, shadowPasses = 0, shadowPassesSkipped = 0, bakedSlots = 0, bakedMovingSlots = 0, remadeMaterials = 0, remadeGroups = 0, instanceKinds = emptyInstanceKinds() }

    /// 上げ直した物と捨てた物の数を 1 行に（どれも 0 なら "-"）。並びは Scene3dCounts の欄の順。
    pub def uploadsText(c: Scene3dCounts): String =
        nonZeroText(("mesh", c#meshUploads) :: ("evict", c#meshEvictions) :: ("tex3d", c#texture3dUploads) :: ("mip", c#mipCopies) ::
                    ("material", List.length(c#materialBuilds)) :: ("joints", c#jointUploads) :: ("targets", c#targetRebuilds) ::
                    ("shadow redraws", c#shadowMapsRedrawn) :: ("remade materials", c#remadeMaterials) :: ("remade groups", c#remadeGroups) :: Nil)

    /// CPU の区間を 1 行に（ms は小数 2 桁・区間が無ければ "-"）。
    pub def cpuPhasesText(c: Scene3dCounts): String =
        if (List.isEmpty(c#cpuPhases)) "-"
        else c#cpuPhases |> List.map(p -> "${fst(p)} ${msText(snd(p))}") |> String.intercalate(", ")

    /// 2 コマぶんの数を足す（cpuPhases は同じ名前どうしを足し、初めて出た順に並べる）。
    pub def addScene3dCounts(a: Scene3dCounts, b: Scene3dCounts): Scene3dCounts =
        let { instances = a_instances, drawn = a_drawn, drawCalls = a_drawCalls, droppedPointLights = a_droppedPointLights,
              droppedSpotLights = a_droppedSpotLights, meshUploads = a_meshUploads, meshEvictions = a_meshEvictions,
              texture3dUploads = a_texture3dUploads, mipCopies = a_mipCopies, materialBuilds = a_materialBuilds, jointUploads = a_jointUploads,
              targetRebuilds = a_targetRebuilds, cpuPhases = a_cpuPhases, batchBreaks = a_batchBreaks, billboardRuns = a_billboardRuns,
              billboardImages = a_billboardImages, shadowMapsReused = a_shadowMapsReused, shadowMapsRedrawn = a_shadowMapsRedrawn,
              shadowPasses = a_shadowPasses, shadowPassesSkipped = a_shadowPassesSkipped, bakedSlots = a_bakedSlots, bakedMovingSlots = a_bakedMovingSlots,
              remadeMaterials = a_remadeMaterials, remadeGroups = a_remadeGroups, instanceKinds = a_instanceKinds | _ } = a;
        let { instances = b_instances, drawn = b_drawn, drawCalls = b_drawCalls, droppedPointLights = b_droppedPointLights,
              droppedSpotLights = b_droppedSpotLights, meshUploads = b_meshUploads, meshEvictions = b_meshEvictions,
              texture3dUploads = b_texture3dUploads, mipCopies = b_mipCopies, materialBuilds = b_materialBuilds, jointUploads = b_jointUploads,
              targetRebuilds = b_targetRebuilds, cpuPhases = b_cpuPhases, batchBreaks = b_batchBreaks, billboardRuns = b_billboardRuns,
              billboardImages = b_billboardImages, shadowMapsReused = b_shadowMapsReused, shadowMapsRedrawn = b_shadowMapsRedrawn,
              shadowPasses = b_shadowPasses, shadowPassesSkipped = b_shadowPassesSkipped, bakedSlots = b_bakedSlots, bakedMovingSlots = b_bakedMovingSlots,
              remadeMaterials = b_remadeMaterials, remadeGroups = b_remadeGroups, instanceKinds = b_instanceKinds | _ } = b;
        let names = List.append(a_cpuPhases, b_cpuPhases) |> List.map(fst) |> List.distinct;
        let total = List.append(a_cpuPhases, b_cpuPhases) |> List.foldLeft((acc, p) -> Map.insertWith((x, y) -> x + y, fst(p), snd(p), acc), Map.empty());
        { instances = a_instances + b_instances, drawn = a_drawn + b_drawn, drawCalls = a_drawCalls + b_drawCalls,
          droppedPointLights = a_droppedPointLights + b_droppedPointLights, droppedSpotLights = a_droppedSpotLights + b_droppedSpotLights,
          meshUploads = a_meshUploads + b_meshUploads, meshEvictions = a_meshEvictions + b_meshEvictions,
          texture3dUploads = a_texture3dUploads + b_texture3dUploads, mipCopies = a_mipCopies + b_mipCopies,
          materialBuilds = List.append(a_materialBuilds, b_materialBuilds), jointUploads = a_jointUploads + b_jointUploads,
          targetRebuilds = a_targetRebuilds + b_targetRebuilds,
          cpuPhases = names |> List.map(n -> (n, Map.getWithDefault(n, 0i64, total))),
          batchBreaks = addScene3dBatchBreaks(a_batchBreaks, b_batchBreaks),
          billboardRuns = a_billboardRuns + b_billboardRuns, billboardImages = a_billboardImages + b_billboardImages,
          shadowMapsReused = a_shadowMapsReused + b_shadowMapsReused, shadowMapsRedrawn = a_shadowMapsRedrawn + b_shadowMapsRedrawn,
          shadowPasses = a_shadowPasses + b_shadowPasses, shadowPassesSkipped = a_shadowPassesSkipped + b_shadowPassesSkipped,
          bakedSlots = a_bakedSlots + b_bakedSlots, bakedMovingSlots = a_bakedMovingSlots + b_bakedMovingSlots,
          remadeMaterials = a_remadeMaterials + b_remadeMaterials, remadeGroups = a_remadeGroups + b_remadeGroups,
          instanceKinds = addInstanceKinds(a_instanceKinds, b_instanceKinds) }

    /// 作ったシェーダー 1 つ。
    pub type alias ShaderBuild = { name = String, reason = BuildReason }

    /// 作った理由。Changed は同じ名前で中身が違った時で、違う所の抜き書きを持つ。
    pub enum BuildReason with Eq, ToString {
        case First
        case Changed(String)
    }

    /// 何も起きなかったコマ。
    pub def empty(): Diagnostics =
        { submitNs = 0i64, swapNs = 0i64, shaderBuilds = Nil, shaderDeletes = 0, liveShaders = 0,
          drawItems = 0, glyphsAdded = 0, textureUploads = Nil, gpuNs = None, gpuPasses = Nil,
          draw2dCounts = emptyDraw2dCounts(), scene3dCounts = emptyScene3dCounts() }

    def reuseLines(c: Scene3dCounts): List[String] =
        let grouped = c#instanceKinds#grouped;
        let multi = c#instanceKinds#multiMesh;
        let maps = c#shadowMapsReused + c#shadowMapsRedrawn;
        if (grouped == 0 and multi == 0 and maps == 0) Nil
        else {
            let shadows = if (maps == 0) "" else " / shadow reuse ${c#shadowMapsReused}/${maps}";
            "3D grouped ${grouped}/${c#instances} / multi ${multi}${shadows}" :: Nil
        }

    /// 画面の隅に出す数行（ms は小数 2 桁）。描くのはゲームの字の部品（出す所と見た目はゲームが決める）。
    /// 診断は view か hudView の ctx#diagnostics から取る。
    /// World へ写さない — 系で Frame#diagnostics を読むと遊んだ記録と再生が食い違う。出すかどうかの切り替えだけを World に置く。
    /// 1 行目 CPU（submit・swap）・2 行目 GPU（全体と描き先ごと）・3 行目 3D の数（ビルボードの行と絵の種類・落とした光があれば末尾に）・4 行目 2D の描く物とシェーダー・
    /// 5 行目 2D の draw call の数と、続けられなかった理由のうち一番多い物。
    /// 3D を置いたコマだけ、続けて上げ直した物と捨てた物・3D の描き手の CPU の区間・3D の draw call が分かれた理由を足す。
    /// 集約・MultiMesh・影の利用時は末尾に内訳を出す。grouped は明示したグループも含む。
    /// WhyNot: 字は ASCII だけ — ゲームは欧文だけのフォントで描くことがあり、日本語の字は □ に化ける。
    pub def summaryLines(d: Diagnostics): List[String] =
        let gpu = match d#gpuNs {
            case Some(ns) => "GPU ${msText(ns)} ms"
            case None     => "GPU -"
        };
        let passes = d#gpuPasses |> List.map(p -> "${fst(p)} ${msText(snd(p))}") |> String.intercalate(", ");
        let c = d#scene3dCounts;
        ("CPU submit ${msText(d#submitNs)} ms / swap ${msText(d#swapNs)} ms") ::
        (if (passes == "") gpu else "${gpu} (${passes})") ::
        ("3D placed ${Int32.toString(c#instances)} / drawn ${Int32.toString(c#drawn)} / draw calls ${Int32.toString(c#drawCalls)}"
            + billboardsText(c) + droppedLightsText(c)) ::
        ("2D draw items ${Int32.toString(d#drawItems)} / shaders ${Int32.toString(d#liveShaders)}") ::
        ("2D draw calls ${Int32.toString(d#draw2dCounts#drawCalls)}" + topBreakText(draw2dBreakList(d#draw2dCounts#batchBreaks))) ::
        (if (c#instances == 0) Nil
         else ("3D uploads ${uploadsText(c)}") :: ("3D cpu ${cpuPhasesText(c)}") ::
              ("3D batch breaks ${breaksText(scene3dBreakList(c#batchBreaks))}") :: reuseLines(c))

    // ── JSON ──

    // WhyNot: 列を上限なしで出さない — 頁の送りは 1 行 32 KB を超えると sample ごと消え、材質を毎コマ作り直すゲームで診断が丸ごと読めなくなる。
    def jsonListLimit(): Int32 = 16

    def jsonNameLimit(): Int32 = 64

    /// d を JSON の字 1 つにする（改行なし・時間は ms の小数 2 桁・測れない GPU の時間は null）。
    /// " と \ と制御文字は \u00XX まで逃がし、日本語はそのまま。
    /// 列は 16 件・名前は 64 字で切り、切った時だけ最上位に "truncated":true が付く。
    pub def toJson(d: Diagnostics): String =
        let c = d#scene3dCounts;
        let (builds, cutBuilds) = cappedJson(d#shaderBuilds, shaderBuildJson);
        let (materials, cutMaterials) = cappedJson(c#materialBuilds, shaderBuildJson);
        let (uploads, cutUploads) = cappedJson(d#textureUploads, name -> jsonString(clippedName(name)));
        let (passes, cutPasses) = cappedJson(d#gpuPasses, p -> jsonObject(("name", jsonString(clippedName(fst(p)))) :: ("ms", msText(snd(p))) :: Nil));
        let gpu = match d#gpuNs { case Some(ns) => msText(ns) case None => "null" };
        let head = ("submitMs", msText(d#submitNs)) :: ("swapMs", msText(d#swapNs)) :: ("gpuMs", gpu) :: ("gpuPasses", passes) ::
                   ("drawItems", intJson(d#drawItems)) :: ("glyphsAdded", intJson(d#glyphsAdded)) ::
                   ("liveShaders", intJson(d#liveShaders)) :: ("shaderDeletes", intJson(d#shaderDeletes)) ::
                   ("shaderBuilds", builds) :: ("textureUploads", uploads) ::
                   ("draw2d", jsonObject(("drawCalls", intJson(d#draw2dCounts#drawCalls)) ::
                                         ("batchBreaks", countsJson(draw2dBreakList(d#draw2dCounts#batchBreaks))) :: Nil)) ::
                   ("scene3d", scene3dJson(c, materials)) :: Nil;
        jsonObject(if (cutBuilds or cutMaterials or cutUploads or cutPasses) List.append(head, ("truncated", "true") :: Nil) else head)

    def scene3dJson(c: Scene3dCounts, materials: String): String =
        let k = c#instanceKinds;
        let instances = jsonObject(("total", intJson(c#instances)) :: ("grouped", intJson(k#grouped)) ::
                                   ("groupedPerFrame", intJson(k#groupedPerFrame)) :: ("loose", intJson(k#loose)) ::
                                   ("looseBatchable", intJson(k#looseBatchable)) :: ("multiMesh", intJson(k#multiMesh)) :: Nil);
        jsonObject(
            ("instances", instances) :: ("drawn", intJson(c#drawn)) :: ("drawCalls", intJson(c#drawCalls)) ::
            ("droppedPointLights", intJson(c#droppedPointLights)) :: ("droppedSpotLights", intJson(c#droppedSpotLights)) ::
            ("meshUploads", intJson(c#meshUploads)) :: ("meshEvictions", intJson(c#meshEvictions)) ::
            ("texture3dUploads", intJson(c#texture3dUploads)) :: ("mipCopies", intJson(c#mipCopies)) ::
            ("materialBuilds", materials) :: ("jointUploads", intJson(c#jointUploads)) ::
            ("targetRebuilds", intJson(c#targetRebuilds)) ::
            ("cpuPhases", jsonObject(c#cpuPhases |> List.map(p -> (fst(p), msText(snd(p)))))) ::
            ("batchBreaks", countsJson(scene3dBreakList(c#batchBreaks))) ::
            ("billboardRuns", intJson(c#billboardRuns)) :: ("billboardImages", intJson(c#billboardImages)) ::
            ("shadowMapsReused", intJson(c#shadowMapsReused)) :: ("shadowMapsRedrawn", intJson(c#shadowMapsRedrawn)) ::
            ("shadowPasses", intJson(c#shadowPasses)) :: ("shadowPassesSkipped", intJson(c#shadowPassesSkipped)) ::
            ("bakedSlots", intJson(c#bakedSlots)) :: ("bakedMovingSlots", intJson(c#bakedMovingSlots)) ::
            ("remadeMaterials", intJson(c#remadeMaterials)) :: ("remadeGroups", intJson(c#remadeGroups)) :: Nil)

    def intJson(n: Int32): String = Int32.toString(n)

    /// 先頭から 16 件を f で字にした配列と、切ったか。
    def cappedJson(xs: List[a], f: a -> String): (String, Bool) =
        (jsonArray(List.take(jsonListLimit(), xs) |> List.map(f)), List.length(xs) > jsonListLimit())

    def shaderBuildJson(b: ShaderBuild): String =
        let why = match b#reason {
            case BuildReason.First      => "first"
            case BuildReason.Changed(s) => "changed: ${s}"
        };
        jsonObject(("name", jsonString(clippedName(b#name))) :: ("reason", jsonString(clippedName(why))) :: Nil)

    def clippedName(s: String): String = String.takeLeft(jsonNameLimit(), s)

    /// 理由の名前と数を { "名前": 数 } に。
    def countsJson(named: List[(String, Int32)]): String =
        jsonObject(named |> List.map(p -> (fst(p), intJson(snd(p)))))

    /// 鍵と、すでに JSON の字になっている値の組から { } を作る。
    pub def jsonObject(fields: List[(String, String)]): String =
        "{" + (fields |> List.map(f -> "${jsonString(fst(f))}:${snd(f)}") |> String.intercalate(",")) + "}"

    pub def jsonArray(items: List[String]): String = "[" + String.intercalate(",", items) + "]"

    /// s を JSON の字（" で囲む）にする。
    pub def jsonString(s: String): String =
        "\"" + (String.toList(s) |> List.map(jsonChar) |> String.intercalate("")) + "\""

    def jsonChar(ch: Char): String =
        let cp = Char.toBmpCodePoint(ch);
        if (ch == '"') "\\\""
        else if (ch == '\\') "\\\\"
        else if (cp < 32) "\\u00${hexDigit(cp / 16)}${hexDigit(Int32.remainder(cp, 16))}"
        else "${ch}"

    def hexDigit(n: Int32): String =
        "0123456789abcdef" |> String.toList |> List.nth(n) |> Option.map(ch -> "${ch}") |> Option.getWithDefault("0")

    /// 一番多い理由の字（どれも 0 なら空）。
    def topBreakText(breaks: List[(String, Int32)]): String = match topBreak(breaks) {
        case Some((name, n)) => " / top break ${name} ${Int32.toString(n)}"
        case None            => ""
    }

    /// ビルボードの行と絵の種類の数の字（行が無ければ空）。
    def billboardsText(c: Scene3dCounts): String =
        if (c#billboardRuns == 0) ""
        else " / billboard runs ${Int32.toString(c#billboardRuns)} / images ${Int32.toString(c#billboardImages)}"

    /// 落とした光の数の字（落としていなければ空）。
    def droppedLightsText(c: Scene3dCounts): String =
        if (c#droppedPointLights == 0 and c#droppedSpotLights == 0) ""
        else " / dropped lights point ${Int32.toString(c#droppedPointLights)} / spot ${Int32.toString(c#droppedSpotLights)}"

    /// ナノ秒を ms の小数 2 桁の字に（四捨五入）。
    def msText(ns: Int64): String =
        let hundredths = (ns + 5000i64) / 10000i64;
        let frac = Int64.remainder(hundredths, 100i64);
        "${Int64.toString(hundredths / 100i64)}.${if (frac < 10i64) "0" else ""}${Int64.toString(frac)}"
}
