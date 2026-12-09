// YarnPatch — 台詞の直し（テープの頁・ライブエディタの「ここから遊ぶ」が URL に載せる edit.<行>= など）を、シナリオへ当てる（純粋）。
// 行は「前の文」のハッシュ（YarnLines.textHashOf）で確かめる。行の番号が合っていても前の文が違えば当てない
// （シナリオが書き換わった後に古い直しが別の行へ入らないように）。
//
//   let patch = YarnPatch.fromArgs(startFile, program, args)    始まりのたびに、元の program から作る
//   let shown = YarnPatch.applyTo(patch, program)               直した版（元の program は替えない）
//
// 書式は docs/live-device.md の「talk の始まりの引数」。
pub mod YarnPatch {

    /// 当てる直し。lines = 行 → 後の文、speakers = 行 → 後の話し手の id（spk.<行> を受けた行だけ）、
    /// edited = edit.* を受けたか、quiet = banner=off、skipped = 前の文が合わず当てなかった行の数。
    enum PatchOf({ lines = Map[(String, Int32), String], speakers = Map[(String, Int32), String], edited = Bool, quiet = Bool, skipped = Int32 })

    /// 当てる直し。外から作らせない（none か fromArgs）。
    pub type alias Patch = PatchOf

    /// 何も直さない。
    pub def none(): Patch = PatchOf.PatchOf({ lines = Map.empty(), speakers = Map.empty(), edited = false, quiet = false, skipped = 0 })

    /// edit.<行>[@<file>]=<後の文> を、was.<行>[@<file>] が今の台詞の文のハッシュに合う行にだけ当てる。
    /// 同じ行に spk.<行>[@<file>]=<話し手の id> があれば話し手も替える（話し手の付いた台詞の行だけ）。
    /// @ の無い鍵は startFile の行。edit./was./spk./banner 以外の鍵は見ない。
    // WhyNot: 始めたファイルだけにしない — <<jump>> で別の .yarn のノードへ進むと、そちらで直した行が前の文のまま出る。
    pub def fromArgs(startFile: String, program: Yarn.Program, args: Map[String, String]): Patch =
        let byFile = args |> Map.toList |> List.foldLeft((acc, pair) -> {
            let (key, value) = pair;
            let (bare, file) = splitFile(startFile, key);
            Map.insertWith((fresh, old) -> Map.union(fresh, old), file, Map#{bare => value}, acc)
        }, Map#{startFile => Map.empty()});
        let (lines, speakers, skipped) = byFile |> Map.toList |> List.foldLeft((acc, pair) -> {
            let (file, fileArgs) = pair;
            let (soFarLines, soFarSpeakers, soFarSkipped) = acc;
            let (one, oneSpeakers, oneSkipped) = patchOfFile(file, YarnLines.fileRowsOf(file, program), fileArgs);
            (Map.union(one, soFarLines), Map.union(oneSpeakers, soFarSpeakers), soFarSkipped + oneSkipped)
        }, (Map.empty(), Map.empty(), 0));
        let edited = args |> Map.keysOf |> Set.exists(key -> String.startsWith(prefix = "edit.", key));
        PatchOf.PatchOf({ lines = lines, speakers = speakers, edited = edited, quiet = Map.get("banner", args) == Some("off"), skipped = skipped })

    /// 台詞の行に直しを当てる（直しの無い行はそのまま。話し手も替わる）。
    // WhyNot: parts を元のまま残さない — 画面とバックログは parts のマークアップ・ルビ・{式} から字を組むので、text だけ替えると前の文が出る。
    pub def applyLine(patch: Patch, line: Yarn.Line): Yarn.Line =
        let PatchOf.PatchOf(p) = patch;
        let speaker = Map.get(keyOf(line#source), p#speakers) |> Option.getWithDefault(line#speaker);
        match Map.get(keyOf(line#source), p#lines) {
            case Some(after) => { speaker = speaker, text = after, parts = Yarn.Part.Literal(after) :: Nil | line }
            case None        => line
        }

    /// 直した版のシナリオ。元の program は替えない（直しは毎回、元から当てる）。
    pub def applyTo(patch: Patch, program: Yarn.Program): Yarn.Program =
        Yarn.mapLines(line -> applyLine(patch, line), program)

    /// edit.* を受けたか。
    pub def isEdited(patch: Patch): Bool = let PatchOf.PatchOf(p) = patch; p#edited

    /// banner=off（直した印を出さない）か。印を描くのはゲーム。
    pub def isQuiet(patch: Patch): Bool = let PatchOf.PatchOf(p) = patch; p#quiet

    /// 前の文が合わず当てなかった行の数。
    pub def skippedOf(patch: Patch): Int32 = let PatchOf.PatchOf(p) = patch; p#skipped

    /// 鍵の "edit.23@u.yarn" を ("edit.23", "u.yarn") に。@ の無い鍵は startFile。
    def splitFile(startFile: String, key: String): (String, String) = match String.indexOf({substr = "@"}, key) {
        case Some(at) => (String.sliceLeft(end = at, key), String.sliceRight(start = at + 1, key))
        case None     => (key, startFile)
    }

    /// 1 つのファイルの分（rows はそのファイルの行）。args の鍵は @ を外した形。
    def patchOfFile(file: String, rows: List[YarnLines.Row], args: Map[String, String]): (Map[(String, Int32), String], Map[(String, Int32), String], Int32) =
        let edits = args |> Map.toList |> List.filterMap(match (key, after) ->
            String.stripPrefix({substr = "edit."}, key) |> Option.map(n -> (n, after)));
        let byLine = rows |> List.map(r -> (r#line, r)) |> List.toMap;
        let fits = (n: String) -> forM (
            line <- Int32.fromString(n);
            row  <- Map.get(line, byLine);
            _    <- row#say;
            was  <- Map.get("was.${n}", args);
            if YarnLines.textHashOf(row#text) == was
        ) yield line;
        let (applied, skipped) = edits |> List.foldLeft((acc, pair) -> {
            let (done, missed) = acc;
            let (n, after) = pair;
            match fits(n) {
                case Some(line) => (Map.insert((file, line), after, done), missed)
                case None       => (done, missed + 1)
            }
        }, (Map.empty(), 0));
        let speakers = applied |> Map.toList |> List.filterMap(match (key, _) -> {
            let (_, at) = key;
            forM (
                row     <- Map.get(at, byLine);
                said    <- row#say;
                if not String.isEmpty(said#speaker);
                speaker <- Map.get("spk.${Int32.toString(at)}", args);
                if not String.isEmpty(speaker)
            ) yield (key, speaker)
        }) |> List.toMap;
        (applied, speakers, skipped)

    // WhyNot: キーに Yarn.Source をそのまま使わない — record は Order を持たず Map の鍵にできない。
    def keyOf(source: Yarn.Source): (String, Int32) = (source#file, source#line)
}
