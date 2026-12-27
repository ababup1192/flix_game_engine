// UiFonts — Ui が字の幅を測るためのフォントの表。起動時に 1 回読んで Res に置く。
// 利用例: let themes = theme :: Nil;
//         App.withFonts(UiFonts.names(themes), app)
//         UiFonts.loadOrBug(themes, ("gothic", "assets/BIZUDPGothic-Bold.ttf") :: Nil)

pub mod UiFonts {

    use Ui.Internal.Look
    use Ui.Internal.Look.FontsValue

    /// フォントの名前 → 字の送りと上下の高さ。
    pub type alias Fonts = FontsValue

    /// テーマが使うフォントの名前（重なりは 1 つ）。
    pub def names(themes: List[UiTheme.Theme]): List[String] =
        let all = themes |> List.flatMap(t -> {
            let m = Look.partsOf(t)#metrics;
            List.append(m#display#font :: m#heading#font :: m#body#font :: m#caption#font :: m#button#font :: m#numeric#font :: Nil,
                        List.map(e -> { let (_, style) = e; style#font }, Map.toList(m#custom)))
        });
        List.distinct(all)

    /// (名前, TTF の道) の列を読む。
    pub def load(paths: List[(String, String)]): Result[String, Fonts] \ Fs.FileRead =
        loadFrom(paths, Map.empty(), ContentHash.start())

    def loadFrom(paths: List[(String, String)], table: Map[String, FontMetrics.FontMetrics], h: Int64): Result[String, Fonts] \ Fs.FileRead =
        match paths {
            case Nil => Ok(FontsValue.FontsValue(table, ContentHash.finalize(h)))
            case (name, path) :: rest => match faceFrom(name, path) {
                case Err(e) => Err("${name}（${path}）: ${e}")
                case Ok(face) =>
                    let mixed = ContentHash.combine(FontMetrics.fingerprintOf(face), ContentHash.combineString(name, h));
                    loadFrom(rest, Map.insert(name, face, table), mixed)
            }
        }

    /// TTF を読む。TTF が無い時（ブラウザ版）だけ、書き出した font-atlas/<name>.fontmetrics を読む。
    // WhyNot: 壊れた TTF で .fontmetrics へ逃げない — 差し替えた後の古い表で気づかずに並ぶ。
    def faceFrom(name: String, path: String): Result[String, FontMetrics.FontMetrics] \ Fs.FileRead =
        match Fs.FileRead.readBytes(path) {
            case Ok(bytes) => FontMetrics.parse(bytes)
            case Err(IoError.IoError(IoError.ErrorKind.NotFound, _)) => FontMetrics.loadBaked("font-atlas/${name}.fontmetrics")
            case Err(IoError.IoError(_, reason)) => Err(reason)
        }

    /// load して、読めない時と themes の名前が足りない時は起動を止める。
    pub def loadOrBug(themes: List[UiTheme.Theme], paths: List[(String, String)]): Fonts \ Fs.FileRead =
        match load(paths) {
            case Err(e) => bug!("UiFonts: フォントを読めない — ${e}")
            case Ok(fonts) =>
                let have = paths |> List.map(fst) |> List.toSet;
                let missing = names(themes) |> List.filter(n -> not Set.memberOf(n, have));
                if (List.isEmpty(missing)) fonts
                else bug!("UiFonts: テーマが使うフォントの道が無い — ${List.join(", ", missing)}")
        }

    /// どの字も 1 em の仮の表（テストでフォントを読まない時）。
    pub def fixedEm(names: List[String]): Fonts =
        let face = FontMetrics.fixedEm();
        let h = List.foldLeft((acc, n) -> ContentHash.combineString(n, acc), ContentHash.start(), names);
        FontsValue.FontsValue(
            List.foldLeft((m, n) -> Map.insert(n, face, m), Map.empty(), names),
            ContentHash.finalize(ContentHash.combine(FontMetrics.fingerprintOf(face), h)))
}
