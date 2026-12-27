// Render3d.SceneList — 3D の場面 1 つの batch を描く行の列（RenderList の 3D の分。計画の側が pass ごとに作り（buildScenePasses）、GL の backend は Render3d.GlRows・WebGPU の backend は Render3d.WebGpuRows が流す）。
// 1 行 = 形 1 つの集まりを 1 回の instanced draw で描く（頂点の色の物・骨つきの物・不透明の材質の物・半透明の材質の物）か、同じ絵の板の並びを 1 回の instanced draw で描く。空は行にしない。
// 影の地図の pass の行（buildShadowList・計画は Render3d.ShadowMaps）は頂点の色の行と骨つきの行と、その後に地図に描くビルボードの行で、backend は形（ビルボードは α で切った板）を深度で描く。
// rows は 1 行 rowStride() 個（欄の番号は col* の def・読むのは名前の読み出し口）: 0=種類（kindCodeOf） 1=材質の表の番号（Render3d.Batch.handleOfMaterialBatch。頂点の色と骨つきは 0） 2=材質の順の番号（Render3d.Batch.orderOfMaterialBatch。同じく 0）
//   3=1 体ごとの値の先頭 4=描く物の数（0 なら描かず、形と絵を今のコマで使った物として数えるだけ） 5=1 つの draw call に分かれた理由（Render3d.Counts.breakSlotOf）
//   6=フラグ（flag*: 両面・alpha to coverage・法線マップ・前の材質の行と同じ付け方・lightmap） 7=形の番号（Render3d.MeshTable。backend は行を流す前にこの番号の形を作り、描く時にこの番号で引く）
//   8=材質の値の先頭（values の位置・材質の行で描く物がある時だけ。ほかは -1） 9=絵の組の先頭（reads の組の番号） 10=絵の組の数。
//   ビルボードの行（SceneRowKind.Billboard・billboardRunsOf）は、来た順で続く同じ絵の板の並び（視錐台の外の板は行にしない）か、絵が見つからない板 1 枚:
//   1=全体の登録の絵の番号（RegisteredTexture#texId・見つからなければ -1） 4=並びの板の数（見つからない行は 0）
//   5=分かれた理由（Billboard） 7=-1 8=並びの頭の板の値の先頭（並びの板の値は billboardValueFloats() 個ずつ続く。見つからない行は -1） で、ほかの欄は 0。
//   GL と WebGPU は欄 8 の値のある行だけを、欄 1 の絵で 欄 4 の数の instance で描く。
//   行の順が描く順（頂点の色 → 骨つき → 不透明の材質を順の番号で → firstBillboard 行目からビルボードを場面の来た順で（同じ絵が続く板は 1 行）
//   → firstBlended 行目から半透明の材質を計画が並べた順（遠い物から・1 行 1 体））。
//   backend はこの順で 3 つに分けて流す: firstBillboard の前の行（深度を書く）→ ビルボードの行（深度を書く・α < 0.5 を捨てる）→ 残りの行（深度を読むが書かずに α で重ねる）。
// heads は行ごとの頭の物（形・lightmap・タンジェントを読む。ビルボードの行は無いので headAt を呼ばない）・materials は材質の行の材質（firstMaterial 行目からの並び・半透明の行も含む・
// ビルボードの行の所は空きで materialAt は None）・billboards はビルボードの行の頭の板（firstBillboard 行目からの並び・見つからない絵の名前を引く）。
// values（Float32）と reads（Int32）は材質の行の draw ごとの値と絵の組（並びは Render3d.MaterialValues の頭）と、その後ろにビルボードの値（並びは billboardValueFloats）。
// GL は今も材質の uniform を materials から差し（values と reads の材質の分を使うのは WebGPU）、ビルボードの値は両方の backend が instance の値として読む。
// WhyNot: 行ごとに MeshBatch の record を backend へ渡さない — backend 2 つが分かれ目に読む欄（種類・材質・範囲・理由・フラグ）を、GL の側で引き直さずに同じ物を読む。
mod Render3d.SceneList {
    import java.lang.Object
    use Render3d.{MeshDraw, TextureSource}
    use Render3d.Batch.{MaterialBatch, MeshBatch}
    use Render3d.Counts.{BatchBreak, breakSlotOf}
    use Render3d.MaterialValues
    use Render3d.MeshTable
    use Render3d.ScenePlan.{BillboardDraw, SceneDraws, ScenePassSpec, ScenePlan}
    use Render3d.Batch.{isSkinned}
    use Render3d.TextureTable3d

    pub type alias SceneList = {
        rows = Array[Int32, Global], heads = Array[MeshDraw, Global], materials = Array[Scene3d.MaterialFields, Global], firstMaterial = Int32, firstBillboard = Int32,
        firstBlended = Int32, billboards = Array[Scene3d.BillboardFields, Global], count = Int32, values = Array[Float32, Global], reads = Array[Int32, Global],
        firstCopy = Int32, firstLateCopy = Int32, blendedCopy = Int32, decals = Int32, redraws = Bool
    }

    /// 場面 1 つの pass と、その pass で流す行の列（列の順に pass を積む）。
    pub type alias ScenePasses = List[(ScenePassSpec, SceneList)]

    /// 行を作る時に番号を振る表（backend が持ち、計画が育てる）。meshes = 形の表・textures = 絵の表・layouts = 材質の値の並びの元・
    /// gen = 番号を振る時の世代・gpuMip = 段を GPU に作らせる backend か（絵の表の鍵）・textureOf = 全体の登録の絵・
    /// flipsTargetV = ビルボードの貼る範囲の v を、レンダーターゲットの絵（RegisteredTexture#flipped）なら上下に返すか（GL は行 0 が下なので真・WebGPU は偽）。
    pub type alias Tables = {
        meshes = MeshTable.Table, textures = TextureTable3d.Table, layouts = MaterialValues.Layouts, gen = Int64, gpuMip = Bool,
        textureOf = String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, flipsTargetV = Bool
    }

    /// 行を作る 1 回の材料。naming = 絵の名前を番号へ引く元・time = 場面の時刻（材質の uTime）・shaderParams = 場面の共通の値・flipsTargetV = Tables の同じ欄・
    /// carriedCopy = 場面の持ち越した集まりに写しを読む行があるか（あれば、場面の行にその材質が無くてもデカールの板を写しの前へ集める）・
    /// redraws = 映り込みだけを読む行が、写しの前に描いた物の描き直しか（奥行きの書き出しの場面は描き直さない）。
    pub type alias Context = { meshes = MeshTable.Table, layouts = MaterialValues.Layouts, naming = MaterialValues.Naming, time = Float64, shaderParams = Map[String, Float64], flipsTargetV = Bool, carriedCopy = Bool, redraws = Bool }

    /// 1 体ごとの値の番号を振り終えた場面の計画 plan を、pass ごとの行の列にする（今は場面の置いた物を描く pass 1 つ）。
    /// 行の形と材質の絵の番号は ctx（plan の場面の contextOf）で振る（GPU には作らない・lastUsed は Tables#gen）。
    /// packMaterials は WebGPU の材質バッファを詰めるときだけ有効。GL は bindMaterial が元の材質から直接設定する。
    pub def buildScenePasses(packMaterials: Bool, ctx: Context, plan: ScenePlan[MeshBatch]): ScenePasses \ IO =
        (plan#mainPass, sceneRows(packMaterials, ctx, plan#draws)) :: Nil

    /// 場面 scene の行を tables で作る材料。同じ場面の行の列と影の pass（Render3d.ShadowMaps.buildPasses）は 1 つを分け合う。
    // WhyNot: 行の列と影の pass がそれぞれ作らない — 場面の textures の Map を毎コマ 2 回作る。
    pub def contextOf(tables: Tables, scene: Scene3d.Scene3dCmd): Context =
        contextWith(tables, sourceOf(tables#textureOf, scene), scene)

    /// 場面 scene の材質の Tex の名前を絵に引く元（textureOf = 全体の登録）。
    pub def sourceOf(textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, scene: Scene3d.Scene3dCmd): TextureSource =
        { textureOf = textureOf, own = scene#textures |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap }

    /// contextOf の、場面の絵を引く元 source を作ってある形（source の textureOf は tables#textureOf と同じ物を渡す）。
    pub def contextWith(tables: Tables, source: TextureSource, scene: Scene3d.Scene3dCmd): Context =
        let redraws = match scene#output {
            case Scene3d.Output.Color    => true
            case Scene3d.Output.Depth(_) => false
        };
        { meshes = tables#meshes, layouts = tables#layouts, time = scene#time, shaderParams = scene#shaderParams, flipsTargetV = tables#flipsTargetV, carriedCopy = false, redraws = redraws,
          naming = { source = source, gpuMip = tables#gpuMip, textures = tables#textures, gen = tables#gen } }

    /// ctx に、場面の持ち越した集まりの行 carried のどれかが写しを読むか（hasCopyRows）を入れた物。
    pub def withCarriedCopyOf(carried: List[SceneList], ctx: Context): Context =
        { carriedCopy = List.exists(hasCopyRows, carried) | ctx }

    /// 行の種類（欄 0）。VertexColor = 材質の無い骨の無い物・Skinned = 材質の無い骨つきの物・Material = 材質の物（半透明も）・Billboard = 同じ絵の板の並び。
    pub enum SceneRowKind with Eq, ToString {
        case VertexColor
        case Skinned
        case Material
        case Billboard
    }

    /// 行 row の種類。
    pub def kindAt(list: SceneList, row: Int32): SceneRowKind \ IO = kindOfCode(rowAt(list, row, colKind()))

    /// 欄 0 の番号 → 種類（範囲の外は書く側の誤り）。
    pub def kindOfCode(code: Int32): SceneRowKind = match code {
        case 1 => SceneRowKind.VertexColor
        case 2 => SceneRowKind.Skinned
        case 3 => SceneRowKind.Material
        case 4 => SceneRowKind.Billboard
        case _ => bug!("Render3d.SceneList: 行の種類の番号 ${code} は無い")
    }

    /// 種類 → 欄 0 の番号。
    pub def kindCodeOf(kind: SceneRowKind): Int32 = match kind {
        case SceneRowKind.VertexColor => 1
        case SceneRowKind.Skinned     => 2
        case SceneRowKind.Material    => 3
        case SceneRowKind.Billboard   => 4
    }

    /// ビルボードの行の値の float の数: 立てる点の xyz と光の当て方（0 = 当てない・1 = 当てる・2 = 当てて太陽の影も受ける）・anchor の xy と size の xy・
    /// 貼る範囲の uv（左上 u・v と幅・高さ。上の行が v = 0・flipsTargetV ならレンダーターゲットの絵は返した値）・線形へ戻した tint の rgb と、
    /// 影を受ける点を太陽の方へ進める長さ（Scene3d.Backend.billboardShadowOffsetOf。受けない物は 0）。
    pub def billboardValueFloats(): Int32 = 16

    /// フラグの bit。
    pub def flagDoubleSided(): Int32 = 1
    pub def flagCoverage(): Int32 = 2
    pub def flagNormalMap(): Int32 = 4
    /// 前に描いた材質の行と同じプログラム・値・絵で描く（backend は付け直さずに draw だけ出してよい）。
    pub def flagSameBinding(): Int32 = 8
    /// lightmap の版（絵の組の末尾が行の頭の物の lightmap）。
    pub def flagLightmap(): Int32 = 16
    /// 不透明の写しを読む材質（ProgramKind の opaqueCopy）。
    pub def flagReadsCopy(): Int32 = 32
    /// 映り込みを写しの上で辿る版か（映り込みを切る場面では立たない）。
    pub def flagTracesCopy(): Int32 = 64

    def rowStride(): Int32 = 11

    // 欄の番号（並びはこのファイルの頭のコメント）。書く側と読み出し口の両方がここを使う。
    def colKind(): Int32 = 0
    def colHandle(): Int32 = 1
    def colOrder(): Int32 = 2
    def colFirst(): Int32 = 3
    def colCount(): Int32 = 4
    def colBreak(): Int32 = 5
    def colFlags(): Int32 = 6
    def colMesh(): Int32 = 7
    def colValues(): Int32 = 8
    def colFirstRead(): Int32 = 9
    def colReadCount(): Int32 = 10

    pub def rowCountOf(list: SceneList): Int32 = list#count

    /// ビルボードの行の頭（無ければ firstBlendedRowOf と同じ）。
    pub def firstBillboardRowOf(list: SceneList): Int32 = list#firstBillboard

    /// 半透明の材質の行の頭（無ければ rowCountOf と同じ）。
    pub def firstBlendedRowOf(list: SceneList): Int32 = list#firstBlended

    /// 写しを読む不透明の行の頭（無ければ firstBillboardRowOf と同じ）。映り込みだけを読む物は、環境マップ版の行を写しを読まない側にも持つ（Render3d.ScenePlan.ReflectorPrepass.withReflectorPrepass）。
    /// 不透明の行は写しを読まない物 → 映り込みだけを読む物（写し 1 を読む）→ 奥が透ける物（写し 2 を読む）の順に並ぶ。
    pub def firstCopyRowOf(list: SceneList): Int32 = list#firstCopy

    /// 奥が透ける不透明の行の頭（写し 2 を読む。映り込みだけを読む行が無ければ firstCopyRowOf と同じ）。
    pub def firstLateCopyRowOf(list: SceneList): Int32 = list#firstLateCopy

    /// 映り込みだけを読む不透明の行（写し 1 を読む）が（視錐台の外の物も含めて）あるか。
    pub def hasEarlyCopyRows(list: SceneList): Bool = list#firstCopy < list#firstLateCopy

    /// hasEarlyCopyRows に、持ち越した集まりの行 carried も数える。写しを 2 回作るかの判定はこれ。
    pub def hasEarlyCopyRowsWith(list: SceneList, carried: List[SceneList]): Bool = hasEarlyCopyRows(list) or List.exists(hasEarlyCopyRows, carried)

    /// 半透明の行のうち、写しの前に描くデカールの板の行の終わり（半透明の行の頭からデカールの行が続く。写しを読む材質の行が無い場面は 0 本で、半透明の行は計画の並びのまま）。
    pub def firstAfterDecalRowOf(list: SceneList): Int32 = list#firstBlended + list#decals

    /// 行 row が、写しの前に環境マップ版で描いた物の描き直しか。描いた物の数には入れない（draw call の数には入れる）。
    pub def isRedrawRow(list: SceneList, row: Int32): Bool = list#redraws and row >= list#firstCopy and row < list#firstLateCopy

    /// 写しを読む材質の行が（視錐台の外の物も含めて）あるか。あれば場面は内側の描き先へ描く。
    pub def hasCopyRows(list: SceneList): Bool = list#firstCopy < list#firstBillboard or list#blendedCopy > 0

    /// hasCopyRows に、場面の持ち越した集まりの行 carried も数える。場面を内側の描き先へ描くか・写しを組むかの判定はこれで 1 か所にそろえる。
    pub def hasCopyRowsWith(list: SceneList, carried: List[SceneList]): Bool = hasCopyRows(list) or List.exists(hasCopyRows, carried)

    /// 持ち越した行のどの範囲を流すか。BeforeCopy = 写しを読まない行・EarlyCopy = 映り込みだけを読む行・LateCopy = 奥が透ける行・Whole = 全部（奥行きの書き出しは写さない）。
    pub enum CarriedPart {
        case Whole
        case BeforeCopy
        case EarlyCopy
        case LateCopy
    }

    /// 持ち越した集まりの行 rows のうち part の範囲（頭の行・終わりの前の行）。持ち越した行はビルボードも半透明も持たないので、全部は不透明の行の終わりまで。
    pub def carriedSpanOf(part: CarriedPart, rows: SceneList): (Int32, Int32) = match part {
        case CarriedPart.Whole      => (0, firstBillboardRowOf(rows))
        case CarriedPart.BeforeCopy => (0, firstCopyRowOf(rows))
        case CarriedPart.EarlyCopy  => (firstCopyRowOf(rows), firstLateCopyRowOf(rows))
        case CarriedPart.LateCopy   => (firstLateCopyRowOf(rows), firstBillboardRowOf(rows))
    }

    /// 写しを読む材質の描く物が 1 つでも視錐台の中にあるか（無いコマは写しを作らない）。
    pub def needsCopy(list: SceneList): Bool \ IO = needsEarlyCopy(list) or needsLateCopy(list)

    /// 映り込みだけを読む材質の描く物が 1 つでも視錐台の中にあるか（写し 1）。
    pub def needsEarlyCopy(list: SceneList): Bool \ IO = anyCopyRowDrawn(list, list#firstCopy, list#firstLateCopy)

    /// 奥が透ける材質（と写しを読む半透明）の描く物が 1 つでも視錐台の中にあるか（写し 2）。
    pub def needsLateCopy(list: SceneList): Bool \ IO =
        anyCopyRowDrawn(list, list#firstLateCopy, list#firstBillboard) or anyCopyRowDrawn(list, list#firstBlended, list#count)

    /// needsEarlyCopy に、持ち越した集まりの行 carried も数える。
    pub def needsEarlyCopyWith(list: SceneList, carried: List[SceneList]): Bool \ IO = needsEarlyCopy(list) or List.exists(needsEarlyCopy, carried)

    /// needsLateCopy に、持ち越した集まりの行 carried も数える。
    pub def needsLateCopyWith(list: SceneList, carried: List[SceneList]): Bool \ IO = needsLateCopy(list) or List.exists(needsLateCopy, carried)

    def anyCopyRowDrawn(list: SceneList, row: Int32, end: Int32): Bool \ IO =
        if (row >= end) false
        else if (countAt(list, row) > 0 and hasFlag(list, row, flagReadsCopy())) true
        else anyCopyRowDrawn(list, row + 1, end)

    /// 奥が透ける材質（と写しを読む半透明）の視錐台の中の物に、映り込みを写しの上で辿る物があるか（写し 2 の mip が要るか）。
    pub def tracesLateCopyWith(list: SceneList, carried: List[SceneList]): Bool \ IO =
        let one = (l: SceneList) -> anyTracedRowDrawn(l, l#firstLateCopy, l#firstBillboard) or anyTracedRowDrawn(l, l#firstBlended, l#count);
        one(list) or List.exists(one, carried)

    def anyTracedRowDrawn(list: SceneList, row: Int32, end: Int32): Bool \ IO =
        if (row >= end) false
        else if (countAt(list, row) > 0 and hasFlag(list, row, flagTracesCopy())) true
        else anyTracedRowDrawn(list, row + 1, end)

    /// 絵が見つからなかったビルボードの行の絵の名前（行の順）。
    pub def missingBillboardTexturesOf(list: SceneList): List[String] \ IO =
        List.range(list#firstBillboard, list#firstBlended) |> List.filter(row -> textureIdAt(list, row) < 0) |> List.map(row -> billboardAt(list, row)#texture)

    /// 絵のあるビルボードの行が貼る全体の登録の絵の番号（行の順。同じ絵が離れた行に出れば何度も入る）。
    pub def billboardTexturesOf(list: SceneList): List[Int32] \ IO =
        List.range(list#firstBillboard, list#firstBlended) |> List.map(row -> textureIdAt(list, row)) |> List.filter(t -> t >= 0)

    /// ビルボードの行 row の中身。
    pub def billboardAt(list: SceneList, row: Int32): Scene3d.BillboardFields \ IO = unsafe { Read[Global] } as IO {
        Array.get(row - list#firstBillboard, list#billboards)
    }

    /// 行 row の欄 col（並びはこのファイルの頭のコメント）。外からは名前の読み出し口で読む。
    def rowAt(list: SceneList, row: Int32, col: Int32): Int32 \ IO = unsafe { Read[Global] } as IO {
        Array.get(row * rowStride() + col, list#rows)
    }

    /// 材質の行 row の材質の表の番号（Render3d.Batch.handleOfMaterialBatch。頂点の色と骨つきの行は 0）。
    pub def materialHandleAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colHandle())

    /// ビルボードの行 row の全体の登録の絵の番号（RegisteredTexture#texId・見つからなければ −1）。
    pub def textureIdAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colHandle())

    /// 材質の行 row の材質の順の番号（Render3d.Batch.orderOfMaterialBatch）。
    pub def materialOrderAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colOrder())

    /// 行 row の 1 体ごとの値の先頭。
    pub def firstInstanceAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colFirst())

    /// 行 row の描く物の数（ビルボードの行は並びの板の数）。
    pub def countAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colCount())

    /// 行 row が 1 つの draw call に分かれた理由（Render3d.Counts.breakSlotOf の番号）。
    pub def breakSlotAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colBreak())

    /// 材質の行 row の絵の組の数。
    pub def readCountAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colReadCount())

    pub def headAt(list: SceneList, row: Int32): MeshDraw \ IO = unsafe { Read[Global] } as IO {
        Array.get(row, list#heads)
    }

    /// 行 row の形の番号（Render3d.MeshTable）。
    pub def meshAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colMesh())

    /// 材質の行 row の材質（頂点の色と骨つきとビルボードの行は None）。
    pub def materialAt(list: SceneList, row: Int32): Option[Scene3d.MaterialFields] \ IO = unsafe { Read[Global] } as IO {
        if (row < list#firstMaterial or (row >= list#firstBillboard and row < list#firstBlended)) None else Some(Array.get(row - list#firstMaterial, list#materials))
    }

    /// 行 row の材質の値の先頭（values の位置。値の無い行は -1）。
    pub def valuesAt(list: SceneList, row: Int32): Int32 \ IO = rowAt(list, row, colValues())

    /// 材質の行 row の値の位置を at にする（同じ中身の値を前の行と分け合う時・Render3d.StaticRows）。
    pub def setValuesAt(list: SceneList, row: Int32, at: Int32): Unit \ IO = unsafe { Write[Global] } as IO {
        Array.put(at, row * rowStride() + colValues(), list#rows)
    }

    /// 行 row の絵の組の k 番目の欄 col（並びは Render3d.MaterialValues の頭）。
    pub def readAt(list: SceneList, row: Int32, k: Int32, col: Int32): Int32 \ IO = unsafe { Read[Global] } as IO {
        Array.get((rowAt(list, row, colFirstRead()) + k) * MaterialValues.readStride() + col, list#reads)
    }

    /// 行 row のフラグに flag が立っているか。
    pub def hasFlag(list: SceneList, row: Int32, flag: Int32): Bool \ IO = Int32.bitwiseAnd(rowAt(list, row, colFlags()), flag) != 0

    /// 場面の batch とビルボードを描く順の行にする（ビルボードは不透明の行の後に来た順・半透明の blended は計画が並べた順のまま末尾へ）。形と材質の絵の番号は ctx の表で振る。
    // WhyNot: 半透明の頭の行の「前の材質の行と同じ付け方」を不透明の最後の行から続けて見ない — 間にビルボードの行が来て、GL の drawBlendedRows は
    //   付けた物の控えを新しく作って始めるので、頭の行に同じ付け方のフラグがあるとプログラムを付けずに描く。
    pub def buildSceneList(ctx: Context, draws: SceneDraws[MeshBatch]): SceneList \ IO =
        sceneRows(true, ctx, draws)

    // 配置とコピーの境界だけを決める。時刻・絵の番号・可視性による行の値はここで保存しない。
    enum OpaqueOrder {
        case Ordered(List[MaterialBatch[MeshBatch]], Int32, Int32, Int32)
    }

    // Planner の順が通常 → 反射 → 透過ならその並びをそのまま使う。
    def opaqueOrder(rows: List[MaterialBatch[MeshBatch]], rest: List[MaterialBatch[MeshBatch]], n: Int32, copies: Int32, late: Int32): OpaqueOrder =
        match rest {
            case Nil => OpaqueOrder.Ordered(rows, n, copies, late)
            case d :: tail =>
                if (not Render3d.ProgramKey.opaqueCopyOfKind(Render3d.Batch.kindOfMaterialBatch(d))) {
                    if (copies == 0) opaqueOrder(rows, tail, n + 1, copies, late)
                    else reorderOpaque(rows)
                } else if (force Render3d.Batch.materialOfMaterialBatch(d)#seesThrough)
                    opaqueOrder(rows, tail, n + 1, copies + 1, late + 1)
                else if (late == 0) opaqueOrder(rows, tail, n + 1, copies + 1, late)
                else reorderOpaque(rows)
        }

    // 水やガラス越しに反射が見えるよう、各段内の描画順を保って分ける。
    def reorderOpaque(rows: List[MaterialBatch[MeshBatch]]): OpaqueOrder =
        let (copy, plain) = List.partition(d -> Render3d.ProgramKey.opaqueCopyOfKind(Render3d.Batch.kindOfMaterialBatch(d)), rows);
        let (late, early) = List.partition(d -> force Render3d.Batch.materialOfMaterialBatch(d)#seesThrough, copy);
        let copies = List.length(copy);
        OpaqueOrder.Ordered(List.append(plain, List.append(early, late)), List.length(plain) + copies, copies, List.length(late))

    // ビルボードは GL でも values から VBO へ送る。材質の値を省いた場合は先頭から詰める。
    def sceneRows(packMaterials: Bool, ctx: Context, draws: SceneDraws[MeshBatch]): SceneList \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let shapes = List.length(draws#plain) + List.length(draws#skinned);
        let OpaqueOrder.Ordered(opaque, opaqueCount, copies, late) = opaqueOrder(draws#opaque, draws#opaque, 0, 0, 0);
        let firstBillboard = shapes + opaqueCount;
        let runs = draws#billboards |> List.map(b -> (b, textureOfBillboard(ctx, b#fields))) |> billboardRunsOf;
        let firstBlended = firstBillboard + List.length(runs);
        let count = firstBlended + List.length(draws#blended);
        // WhyNot: デカールの板を写しの前に描くため、写しを読む材質のある場面だけ半透明の行の頭へ集める — 無い場面の並びを替えると既存の絵の重なり方が変わる。
        let blendedCopy = List.length(List.filter(d -> Render3d.ProgramKey.opaqueCopyOfKind(Render3d.Batch.kindOfMaterialBatch(d)), draws#blended));
        let groupsDecals = copies > 0 or blendedCopy > 0 or ctx#carriedCopy;
        let (decalBlended, otherBlended) = if (groupsDecals) List.partition(d -> Render3d.Batch.materialOfMaterialBatch(d)#decal, draws#blended) else (Nil, draws#blended);
        let pairs = (ds: List[MaterialBatch[MeshBatch]]) -> if (packMaterials) layoutPairsOf(ctx, ds) else Nil;
        let opaquePairs = pairs(opaque);
        let decalPairs = pairs(decalBlended);
        let laterPairs = pairs(otherBlended);
        let both = List.append(opaquePairs, List.append(decalPairs, laterPairs));
        let materialTotal = List.sumWith(dl -> Option.getWithDefault(0, Option.map(MaterialValues.valueSizeOf, snd(dl))), both);
        let readTotal = both |> List.sumWith(match (d, l) -> Option.getWithDefault(0, Option.map(x -> MaterialValues.readCountOf(x, Render3d.Batch.kindOfMaterialBatch(d)), l)));
        let list = { rows = Array.repeat(Global, Int32.max(1, count * rowStride()), 0), heads = Array.empty(Global, count),
                     materials = Array.empty(Global, count - shapes), firstMaterial = shapes, firstBillboard = firstBillboard, firstBlended = firstBlended,
                     billboards = runHeadsOf(runs), count = count,
                     firstCopy = firstBillboard - copies, firstLateCopy = firstBillboard - late, blendedCopy = blendedCopy, decals = List.length(decalBlended), redraws = ctx#redraws,
                     values = Array.repeat(Global, Int32.max(1, materialTotal + billboardFloatsOf(runs)), 0.0f32),
                     reads = Array.repeat(Global, Int32.max(1, readTotal * MaterialValues.readStride()), 0) };
        let next = Array#{0, 0, 0, 0} @ Global;
        draws#plain |> List.forEach(b -> putShapeRow(list, next, ctx, SceneRowKind.VertexColor, BatchBreak.Mesh, b));
        draws#skinned |> List.forEach(b -> putShapeRow(list, next, ctx, SceneRowKind.Skinned, BatchBreak.Skinned, b));
        let emit = (ds, packed) -> {
            if (packMaterials) discard List.foldLeft(putMaterialRow(list, next, ctx), None, packed)
            else discard List.foldLeft((prev, d) -> putMaterialRow(list, next, ctx, prev, (d, None)), None, ds)
        };
        emit(opaque, opaquePairs);
        let valueCursor = Array#{materialTotal} @ Global;
        runs |> List.forEach(putBillboardRow(list, next, valueCursor, ctx#flipsTargetV, BatchBreak.Billboard));
        // WhyNot: デカールの行と残りの半透明の行で「前の材質の行と同じ付け方」を続けて見ない — 2 つは別々に描き始め、頭の行に旗があるとプログラムを付けずに描く。
        emit(decalBlended, decalPairs);
        emit(otherBlended, laterPairs);
        list
    }

    /// ビルボードの行 1 つ（板の並び）。texture = 貼る絵（None なら絵が見つからない板 1 枚の、描かない行）・
    /// boards = 来た順の板と、影の地図の点光源の面で板ごとに替わる横の向き（無ければ None）。
    pub type alias BillboardRun = { texture = Option[Scene3dRenderer.RegisteredTexture], boards = List[(Scene3d.BillboardFields, Option[Vec3.Vec3])] }

    /// 来た順の板を行の並びにする: 視錐台の外の板は飛ばし、続く（外の板をまたいでよい）同じ絵の板を 1 つの行にまとめる。絵の見つからない板は外の物も 1 枚 1 行で残す（知らせのため）。
    // WhyNot: 同じ絵の板を来た順を崩して集めない — カメラを向く板はどの画素も同じ深度で、目からの奥行きが同じ板どうしが重なると先に描いた方が勝つ（深度は LESS）。
    pub def billboardRunsOf(boards: List[(BillboardDraw, Option[Scene3dRenderer.RegisteredTexture])]): List[BillboardRun] =
        boards |> List.foldLeft(addToRuns, Nil) |> List.map(r -> { boards = List.reverse(r#boards) | r }) |> List.reverse

    /// 逆の順で育てている行の並び runs へ板 bt を足す（行の中の板も逆の順）。
    def addToRuns(runs: List[BillboardRun], bt: (BillboardDraw, Option[Scene3dRenderer.RegisteredTexture])): List[BillboardRun] =
        let (b, texture) = bt;
        let board = (b#fields, None);
        match (texture, runs) {
            case (None, _)                                                  => { texture = None, boards = board :: Nil } :: runs
            case (Some(_), _) if b#culled                                   => runs
            case (Some(t), last :: rest) if isSameTexture(t, last#texture) => { boards = board :: last#boards | last } :: rest
            case (Some(t), _)                                               => { texture = Some(t), boards = board :: Nil } :: runs
        }

    def isSameTexture(t: Scene3dRenderer.RegisteredTexture, other: Option[Scene3dRenderer.RegisteredTexture]): Bool =
        Option.exists(o -> o#texId == t#texId, other)

    /// 行ごとの頭の板（billboards の欄）。
    def runHeadsOf(runs: List[BillboardRun]): Array[Scene3d.BillboardFields, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        runs |> List.filterMap(r -> List.head(r#boards) |> Option.map(fst)) |> List.toArray(Global)
    }

    /// 行の並び runs の描く板の値の float の数。
    def billboardFloatsOf(runs: List[BillboardRun]): Int32 =
        billboardValueFloats() * List.sumWith(r -> if (Option.isEmpty(r#texture)) 0 else List.length(r#boards), runs)

    /// ビルボード f の絵（全体の登録の絵。見つからなければ None）。
    def textureOfBillboard(ctx: Context, f: Scene3d.BillboardFields): Option[Scene3dRenderer.RegisteredTexture] \ IO = (ctx#naming#source#textureOf)(f#texture)

    /// ビルボードの行を足す（分かれた理由 why）。絵のある行は values の at[0] から板の値を続けて書いて at[0] を進め、欄 4 に板の数を入れる。
    /// flipsV = レンダーターゲットの絵の v を上下に返すか（Context#flipsTargetV）。
    def putBillboardRow(list: SceneList, next: Array[Int32, Global], at: Array[Int32, Global], flipsV: Bool, why: BatchBreak, boardRun: BillboardRun): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let row = Array.get(0, next);
        let base = row * rowStride();
        let rows = list#rows;
        Array.put(kindCodeOf(SceneRowKind.Billboard), base + colKind(), rows);
        Array.put(boardRun#texture |> Option.map(t -> t#texId) |> Option.getWithDefault(-1), base + colHandle(), rows);
        Array.put(breakSlotOf(why), base + colBreak(), rows);
        Array.put(-1, base + colMesh(), rows);
        Array.put(-1, base + colValues(), rows);
        boardRun#texture |> Option.forEach(t -> {
            let v = Array.get(0, at);
            let n = List.length(boardRun#boards);
            Array.put(v, base + colValues(), rows);
            Array.put(n, base + colCount(), rows);
            boardRun#boards |> List.forEachWithIndex((i, board) -> putBillboardValues(list#values, v + i * billboardValueFloats(), board, t, flipsV));
            Array.put(v + n * billboardValueFloats(), 0, at)
        });
        Array.put(row + 1, 0, next)
    }

    /// ビルボード board（板と横の向き）の値を values の at から書く（並びは billboardValueFloats）。t = 貼る絵（uv を絵の大きさで割る）。
    /// flipsV かつ t がレンダーターゲットの絵なら v を上下に返す（1 − v0・0 − dv）。横の向きがあれば tint の rgb の欄に入れる。
    def putBillboardValues(values: Array[Float32, Global], at: Int32, board: (Scene3d.BillboardFields, Option[Vec3.Vec3]), t: Scene3dRenderer.RegisteredTexture,
                           flipsV: Bool): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (f, right) = board;
        let w = Float64.max(1.0, t#width);
        let h = Float64.max(1.0, t#height);
        let r = f#sourceRect;
        let v0 = r#position#y / h;
        let dv = r#size#y / h;
        let flip = flipsV and t#flipped;
        let receives = f#lit and f#receiveShadows;
        // WhyNot: 16 個を List に並べてから forEachWithIndex で書かない — 板 1 枚ごとに箱入りの Float64 の cons を 16 個と
        //   tint のタプル・closure を作る（hd2d で 1 コマ約 500 枚。plans の frame-alloc）。欄の順はそのまま 1 つずつ書く。
        // WhyNot: `0.0 - dv` を `-dv` に替えない — dv が 0 の時に +0.0 と −0.0 で Float32 のビットが変わる。
        Array.put(RenderUtil.f32(f#position#x), at, values);
        Array.put(RenderUtil.f32(f#position#y), at + 1, values);
        Array.put(RenderUtil.f32(f#position#z), at + 2, values);
        Array.put(RenderUtil.f32(if (receives) 2.0 else if (f#lit) 1.0 else 0.0), at + 3, values);
        Array.put(RenderUtil.f32(f#anchor#x), at + 4, values);
        Array.put(RenderUtil.f32(f#anchor#y), at + 5, values);
        Array.put(RenderUtil.f32(f#size#x), at + 6, values);
        Array.put(RenderUtil.f32(f#size#y), at + 7, values);
        Array.put(RenderUtil.f32(r#position#x / w), at + 8, values);
        Array.put(RenderUtil.f32(if (flip) 1.0 - v0 else v0), at + 9, values);
        Array.put(RenderUtil.f32(r#size#x / w), at + 10, values);
        Array.put(RenderUtil.f32(if (flip) 0.0 - dv else dv), at + 11, values);
        // 横の向きがあれば tint の rgb の欄へ。無ければ tint を線形へ戻す（Texture3d.srgbToLinearColor と同じ式を成分ごとに）。
        match right {
            case Some(side) =>
                Array.put(RenderUtil.f32(side#x), at + 12, values);
                Array.put(RenderUtil.f32(side#y), at + 13, values);
                Array.put(RenderUtil.f32(side#z), at + 14, values)
            case None =>
                let c = f#tint;
                Array.put(RenderUtil.f32(Texture3d.srgbToLinear(c#r)), at + 12, values);
                Array.put(RenderUtil.f32(Texture3d.srgbToLinear(c#g)), at + 13, values);
                Array.put(RenderUtil.f32(Texture3d.srgbToLinear(c#b)), at + 14, values)
        };
        Array.put(RenderUtil.f32(if (receives) Scene3d.Backend.billboardShadowOffsetOf(f) else 0.0), at + 15, values)
    }

    /// 材質の batch ごとの値の並びの元（描く物の無い batch は None で、値を書かない）。
    def layoutPairsOf(ctx: Context, ds: List[MaterialBatch[MeshBatch]]): List[(MaterialBatch[MeshBatch], Option[MaterialValues.Layout])] \ IO =
        ds |> List.map(d -> (d, if (Render3d.Batch.batchOfMaterialBatch(d)#count > 0) Some(MaterialValues.layoutOf(ctx#layouts, Render3d.Batch.materialOfMaterialBatch(d))) else None))

    /// 影の地図の pass の行（骨の無い物 plain → 骨つきの物 skinned → 地図に描くビルボード boards の順。どれも分かれた理由は影の pass）。形の番号は ctx の表で振る。
    /// boards = (板, 板ごとの横の向き)（点光源の面は Some で、値の tint の rgb の欄 12〜14 に入れる。太陽の地図は None で、向きは backend が
    /// Render3d.ShadowMaps.ShadowPass#billboardRight で決める）。板は絵の名前で安定に並べ替えてから、続く同じ絵の板を 1 つの行にまとめる。
    /// ビルボードの行の値（values）は場面の行と同じ並び（billboardValueFloats）。
    // WhyNot: 場面の行と同じく来た順のまままとめない — 影の地図は深度だけを LESS で書くので、各画素は描いた物の一番近い深度になり、描く順で地図は変わらない。
    // WhyNot: 板ごとの横の向きのために値の並びを伸ばさない — 影の地図へ描く時は tint を読まず、場面の行と同じ並びのまま WebGPU の頂点の buffer 0 から読める。
    pub def buildShadowList(ctx: Context, plain: List[MeshBatch], skinned: List[MeshBatch], boards: List[(Scene3d.BillboardFields, Option[Vec3.Vec3])]): SceneList \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let shapes = List.length(plain) + List.length(skinned);
        let runs = boards |> List.map(fr -> (fst(fr)#texture, fr)) |> Sort.sortStableBy(fst) |> List.map(snd)
            |> List.map(fr -> ({ fields = fst(fr), culled = false }, textureOfBillboard(ctx, fst(fr)), snd(fr)))
            |> shadowRunsOf;
        let count = shapes + List.length(runs);
        let list = { rows = Array.repeat(Global, Int32.max(1, count * rowStride()), 0), heads = Array.empty(Global, count),
                     materials = Array.empty(Global, 0), firstMaterial = shapes, firstBillboard = shapes, firstBlended = count, firstCopy = shapes, firstLateCopy = shapes, blendedCopy = 0, decals = 0, redraws = false,
                     billboards = runHeadsOf(runs), count = count,
                     values = Array.repeat(Global, Int32.max(1, billboardFloatsOf(runs)), 0.0f32),
                     reads = Array.repeat(Global, 1, 0) };
        let next = Array#{0, 0, 0} @ Global;
        plain |> List.forEach(b -> putShapeRow(list, next, ctx, SceneRowKind.VertexColor, BatchBreak.ShadowPass, b));
        skinned |> List.forEach(b -> putShapeRow(list, next, ctx, SceneRowKind.Skinned, BatchBreak.ShadowPass, b));
        let valueCursor = Array#{0} @ Global;
        runs |> List.forEach(putBillboardRow(list, next, valueCursor, ctx#flipsTargetV, BatchBreak.ShadowPass));
        list
    }

    /// 影の地図の板（並べ替えた後・横の向きつき）を行の並びにする（billboardRunsOf の、向きを板に持たせる版）。
    def shadowRunsOf(boards: List[(BillboardDraw, Option[Scene3dRenderer.RegisteredTexture], Option[Vec3.Vec3])]): List[BillboardRun] =
        let runs = boards |> List.map(btr -> { let (b, t, _) = btr; (b, t) }) |> billboardRunsOf;
        let rights = boards |> List.map(btr -> { let (_, _, r) = btr; r });
        withRights(runs, rights)

    /// 行の並び runs の板へ、来た順の横の向き rights を順に持たせる（runs は外の板を飛ばさない並び = 板の数と rights の数が同じ）。
    def withRights(runs: List[BillboardRun], rights: List[Option[Vec3.Vec3]]): List[BillboardRun] = match runs {
        case Nil       => Nil
        case r :: rest =>
            let n = List.length(r#boards);
            { boards = List.zip(List.map(fst, r#boards), List.take(n, rights)) | r } :: withRights(rest, List.drop(n, rights))
    }

    def putShapeRow(list: SceneList, next: Array[Int32, Global], ctx: Context, kind: SceneRowKind, why: BatchBreak, b: MeshBatch): Unit \ IO =
        putRow(list, next, ctx, kind, (0, 0), b, breakSlotOf(why), 0)

    // ID は描き手の表の中だけで有効。追い出された材質に以前の番号を再発行しない。
    // 先頭用と直前の材質に続ける場合の命令を保持する。GPU の番号、姿勢、描画範囲、時刻は保持しない。
    enum RowCommand {
        case Fixed(Int32, Int32)
        case CheckMesh(Int32)
    }
    enum BindingPlan {
        case BindingPlan(Int64, Int32, Bool, RowCommand, Int64, RowCommand)
    }

    def compileRow(d: MaterialBatch[MeshBatch], previous: Option[MaterialBatch[MeshBatch]]): RowCommand =
        let matches = Option.exists(p -> sameParams(p, d), previous);
        let share = matches and Option.exists(p -> sameInputs(p, d), previous);
        let flags = flagsOf(d) + (if (share) flagSameBinding() else 0);
        if (Render3d.Batch.materialOfMaterialBatch(d)#blend) RowCommand.Fixed(flags, breakSlotOf(BatchBreak.Transparent))
        else if (Render3d.ProgramKey.lightmapOfKind(Render3d.Batch.kindOfMaterialBatch(d))) RowCommand.Fixed(flags, breakSlotOf(BatchBreak.Lightmap))
        else if (isSkinned(Render3d.Batch.batchOfMaterialBatch(d)#head)) RowCommand.Fixed(flags, breakSlotOf(BatchBreak.Skinned))
        else if (matches) RowCommand.CheckMesh(flags)
        else RowCommand.Fixed(flags, breakSlotOf(BatchBreak.Material))

    enum Prior {
        case Drawn(MaterialBatch[MeshBatch], Int64)
    }

    def bindingOf(table: MaterialValues.Layouts, next: Array[Int32, Global], d: MaterialBatch[MeshBatch]): BindingPlan \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = unchecked_cast(Render3d.Batch.materialOfMaterialBatch(d) as Object);
        let code = Render3d.ProgramKey.codeOfKind(Render3d.Batch.kindOfMaterialBatch(d));
        match IdentityCache.lookup(table#bindings, key) {
            case Some(obj) =>
                Array.put(0, 3, next);
                let plan = unchecked_cast(obj as BindingPlan);
                let BindingPlan.BindingPlan(id, variant, skin, _, _, _) = plan;
                if (variant == code and skin == isSkinned(Render3d.Batch.batchOfMaterialBatch(d)#head)) plan else newBinding(table, key, d, id, code)
            case None =>
                Array.put(Array.get(3, next) + 1, 3, next);
                let id = Ref.get(table#lastId) + 1i64;
                Ref.put(id, table#lastId);
                newBinding(table, key, d, id, code)
        }
    }

    def newBinding(table: MaterialValues.Layouts, key: Object, d: MaterialBatch[MeshBatch], id: Int64, code: Int32): BindingPlan \ IO = {
        let first = compileRow(d, None);
        let plan = BindingPlan.BindingPlan(id, code, isSkinned(Render3d.Batch.batchOfMaterialBatch(d)#head), first, 0i64, first);
        IdentityCache.put(table#bindings, key, unchecked_cast(plan as Object));
        plan
    }

    /// d の行を足し、前に描いた材質の batch を返す（描く物の無い batch は前の物を替えない）。layout = d の値の並びの元（描く物の無い batch は None で、値を書かない）。
    /// next = [次の行, 次の値の位置, 次の絵の組, 連続した新規材質の数]。
    def putMaterialRow(list: SceneList, next: Array[Int32, Global], ctx: Context, previous: Option[Prior],
                       dl: (MaterialBatch[MeshBatch], Option[MaterialValues.Layout])): Option[Prior] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (d, layout) = dl;
        let drawn = Render3d.Batch.batchOfMaterialBatch(d)#count > 0;
        // 毎回新しい材質の列では表の更新が照合より重い。残りは直接組み、次のリストで再試行する。
        // ID 0 は登録しない。このリスト中に再び保存経路へ戻らないので、次の行の参照には使われない。
        let (id, command) = if (Array.get(3, next) >= 8) {
            let prior = match previous {
                case Some(Prior.Drawn(p, _)) if drawn and sameProgram(p, d) => Some(p)
                case _ => None
            };
            (0i64, compileRow(d, prior))
        } else {
            let BindingPlan.BindingPlan(id, code, skin, first, prior, continued) = bindingOf(ctx#layouts, next, d);
            // handle と order はフレーム内の番号なので、同じ材質の並びでも毎回確認する。
            let command = match previous {
                case Some(Prior.Drawn(p, pid)) if drawn and sameProgram(p, d) =>
                    if (pid == prior) continued
                    else {
                        let compiled = compileRow(d, Some(p));
                        let plan = BindingPlan.BindingPlan(id, code, skin, first, pid, compiled);
                        IdentityCache.put(ctx#layouts#bindings, unchecked_cast(Render3d.Batch.materialOfMaterialBatch(d) as Object), unchecked_cast(plan as Object));
                        compiled
                    }
                case _ => first
            };
            (id, command)
        };
        let (flags, why) = match command {
            case RowCommand.Fixed(bits, reason) => (bits, if (drawn) reason else breakSlotOf(BatchBreak.Material))
            case RowCommand.CheckMesh(bits) =>
                let different = Option.exists(match Prior.Drawn(p, _) -> not isSameMesh(p, d), previous);
                (bits, breakSlotOf(if (different) BatchBreak.Mesh else BatchBreak.Material))
        };
        let row = Array.get(0, next);
        Array.put(Render3d.Batch.materialOfMaterialBatch(d), row - list#firstMaterial, list#materials);
        putRow(list, next, ctx, SceneRowKind.Material, (Render3d.Batch.handleOfMaterialBatch(d), Render3d.Batch.orderOfMaterialBatch(d)), Render3d.Batch.batchOfMaterialBatch(d), why, flags);
        layout |> Option.forEach(l -> putMaterialValues(list, next, ctx, row, d, l));
        if (drawn) Some(Prior.Drawn(d, id)) else previous
    }

    /// 材質の行 row の値と絵の組を書き、欄 8〜10 に位置を入れる。
    def putMaterialValues(list: SceneList, next: Array[Int32, Global], ctx: Context, row: Int32, d: MaterialBatch[MeshBatch], layout: MaterialValues.Layout): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let at = Array.get(1, next);
        let readAt = Array.get(2, next);
        let readCount = MaterialValues.readCountOf(layout, Render3d.Batch.kindOfMaterialBatch(d));
        MaterialValues.put(ctx#naming, layout, d, ctx#time, ctx#shaderParams, list#values, at, list#reads, readAt * MaterialValues.readStride());
        let rows = list#rows;
        let base = row * rowStride();
        Array.put(at, base + colValues(), rows);
        Array.put(readAt, base + colFirstRead(), rows);
        Array.put(readCount, base + colReadCount(), rows);
        Array.put(at + MaterialValues.valueSizeOf(layout), 1, next);
        Array.put(readAt + readCount, 2, next)
    }

    /// b を a の後に、プログラムと値と絵を付け直さずに描けるか（lightmap は物ごとに絵が違うので付け直す）。
    /// 持ち越す行を付け直しの要らない組に集める所（Render3d.StaticRows.inBindingOrder）も同じ判定を使う。
    pub def isSameBinding(a: MaterialBatch[x], b: MaterialBatch[y]): Bool =
        isSameMaterial(a, b) and sameInputs(a, b)

    def sameInputs(a: MaterialBatch[x], b: MaterialBatch[y]): Bool =
        if (Render3d.ProgramKey.lightmapOfKind(Render3d.Batch.kindOfMaterialBatch(b))) false else
            let left = Render3d.Batch.materialOfMaterialBatch(a);
            let right = Render3d.Batch.materialOfMaterialBatch(b);
            Scene3d.Backend.cutoutUniformOf(left) == Scene3d.Backend.cutoutUniformOf(right) and left#wrap == right#wrap
            and Scene3d.Internal.Wind.uniformOf(left) == Scene3d.Internal.Wind.uniformOf(right)
            and Scene3d.Internal.NormalLayers.keyOf(left) == Scene3d.Internal.NormalLayers.keyOf(right)
            and left#maxMipLevels == right#maxMipLevels
            and normalMapKeyOf(left) == normalMapKeyOf(right) and textureReadsOf(left) == textureReadsOf(right)

    def normalMapKeyOf(m: Scene3d.MaterialFields): Option[(String, Float64, Float64)] = m#normalMap |> Option.map(n -> (n#texture, n#strength, m#heightDepth))

    /// 材質の絵の組（名前と補間。補間は sampler を決める）。
    def textureReadsOf(m: Scene3d.MaterialFields): List[(String, ShaderDoc.FilterMode)] =
        Scene3d.Backend.materialTexReadsOf(m)

    def putRow(list: SceneList, next: Array[Int32, Global], ctx: Context, kind: SceneRowKind, material: (Int32, Int32), b: MeshBatch, why: Int32,
               flags: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let row = Array.get(0, next);
        let rows = list#rows;
        let at = row * rowStride();
        let (handle, order) = material;
        Array.put(kindCodeOf(kind), at + colKind(), rows);
        Array.put(handle, at + colHandle(), rows);
        Array.put(order, at + colOrder(), rows);
        Array.put(b#first, at + colFirst(), rows);
        Array.put(b#count, at + colCount(), rows);
        Array.put(why, at + colBreak(), rows);
        Array.put(flags, at + colFlags(), rows);
        Array.put(MeshTable.numberOf(ctx#meshes, ctx#naming#gen, b#head#fields#mesh), at + colMesh(), rows);
        Array.put(-1, at + colValues(), rows);
        Array.put(b#head, row, list#heads);
        Array.put(row + 1, 0, next)
    }

    def flagsOf(d: MaterialBatch[MeshBatch]): Int32 =
        let kind = Render3d.Batch.kindOfMaterialBatch(d);
        let bit = (on, value) -> if (on) value else 0;
        bit(Render3d.Batch.materialOfMaterialBatch(d)#doubleSided, flagDoubleSided()) + bit(Render3d.ProgramKey.coverageOfKind(kind), flagCoverage()) + bit(Render3d.ProgramKey.normalMapOfKind(kind), flagNormalMap()) + bit(Render3d.ProgramKey.lightmapOfKind(kind), flagLightmap()) + bit(Render3d.ProgramKey.opaqueCopyOfKind(kind), flagReadsCopy()) + bit(Render3d.ProgramKey.screenReflectionsOfKind(kind), flagTracesCopy())

    /// 順の番号・材質のプログラムの番号・params が同じか。
    // WhyNot: 材質の木の鍵（shaderHash）で同じプログラムと見なさない — 64 bit のハッシュで、違う木が同じ鍵になりうる（番号は計画が木で確かめた物）。
    def isSameMaterial(a: MaterialBatch[x], b: MaterialBatch[y]): Bool =
        sameProgram(a, b) and sameParams(a, b)

    def sameProgram(a: MaterialBatch[x], b: MaterialBatch[y]): Bool =
        Render3d.Batch.orderOfMaterialBatch(a) == Render3d.Batch.orderOfMaterialBatch(b)
            and Render3d.Batch.handleOfMaterialBatch(a) == Render3d.Batch.handleOfMaterialBatch(b)

    def sameParams(a: MaterialBatch[x], b: MaterialBatch[y]): Bool =
        Render3d.Batch.materialOfMaterialBatch(a)#params == Render3d.Batch.materialOfMaterialBatch(b)#params

    def isSameMesh(a: MaterialBatch[MeshBatch], b: MaterialBatch[MeshBatch]): Bool =
        Mesh3d.contentHash(Render3d.Batch.batchOfMaterialBatch(a)#head#fields#mesh) == Mesh3d.contentHash(Render3d.Batch.batchOfMaterialBatch(b)#head#fields#mesh)
}
