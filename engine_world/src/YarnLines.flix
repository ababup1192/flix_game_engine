// YarnLines — ノードの行の一覧（台詞とコマンドの行）と、行の文のハッシュ。
// 「ここから遊ぶ」の始める行・台詞の直し（YarnPatch）・Conversation の始まりが同じ見方を使う。
// 木を替える物は Yarn（Yarn.mapLines）、見方はここ。
//
//   YarnLines.rowsOf(node)                                  行の一覧（書いた順）
//   YarnLines.startLineOf(rows, Some(12), Some(hash))       前の文のハッシュで確かめた始める行
//   YarnLines.sayLineBefore(rows, 24)                       コマンドの行なら直前の台詞の行
//
// 書式（URL の鍵・コマンドの行の字）は docs/live-device.md の「talk の始まりの引数」。
pub mod YarnLines {

    /// ノードの 1 行（台詞とコマンドの行。Yarn Spinner の line = 台詞の行より広い）。
    /// text = 台詞の文か "<<名前 引数…>>"。say = 台詞の行なら Some（直しを当てられるのは台詞だけ）。
    pub type alias Row = { line = Int32, text = String, say = Option[Yarn.Line] }

    /// ノードの行（選択肢と <<if>> の中も書いた順）。<<set>> と <<stop>> は字を持たないので載せない。
    pub def rowsOf(node: Yarn.Node): List[Row] = statementRows(node#body)

    /// file に書いたノード全部の行。
    // WhyNot: 始めたノードの行だけにしない — 直しはファイルの行の番号で渡るので、<<jump>> の先のノードの行にも当てる。
    pub def fileRowsOf(file: String, program: Yarn.Program): List[Row] =
        Yarn.nodeNames(program) |> List.filterMap(name -> Yarn.nodeOf(name, program))
            |> List.filter(n -> n#source#file == file) |> List.flatMap(rowsOf)

    /// UTF-8 の FNV-1a 32bit を 16 進 8 桁で（Tape の頁・エディタと同じ字・同じ計算）。
    // WhyNot: ContentHash.fnv1aStep（64bit）を使わない — 頁とエディタは 32bit の 8 桁で、別の値になる。
    pub def textHashOf(text: String): String =
        let mask = 0xFFFFFFFFi64;
        let hash = String.toBytes(text) |> Vector.foldLeft((h, b) ->
            Int64.bitwiseAnd(Int64.bitwiseXor(h, Int64.bitwiseAnd(Int8.toInt64(b), 0xFFi64)) * 16777619i64, mask), 2166136261i64);
        List.range(0, 8) |> List.map(i -> {
            let nibble = Int64.bitwiseAnd(Int64.rightShift(hash, 4 * (7 - i)), 0xFi64);
            Char.toString(String.charAt(Int64.tryToInt32(nibble) |> Option.getWithDefault(0), "0123456789abcdef"))
        }) |> String.flatten

    /// 始める行。at（前の文のハッシュ）が無ければ line のまま（Studio の会話のプレビュー・bin/fge talk goto）。
    /// at がある時は、line の今の文が合えば line、合わなければ同じ文の行をノードの中で探し、無ければノードの頭（0）。
    pub def startLineOf(rows: List[Row], line: Option[Int32], at: Option[String]): Int32 = match at {
        case None       => Option.getWithDefault(0, line)
        case Some(hash) =>
            let matches = (r: Row) -> textHashOf(r#text) == hash;
            let here = line |> Option.flatMap(n -> rows |> List.find(r -> r#line == n)) |> Option.filter(matches);
            let found = if (Option.isEmpty(here)) rows |> List.find(matches) else here;
            found |> Option.map(r -> r#line) |> Option.getWithDefault(0)
    }

    /// line がコマンドの行で、その前に台詞があれば、直前の台詞の行。
    /// コマンドを先に済ませると演出が見えず次の台詞だけが出るので、呼ぶ側は直前の台詞から始めて 1 回送る。
    pub def sayLineBefore(rows: List[Row], line: Int32): Option[Int32] =
        let isCommand = rows |> List.exists(r -> r#line == line and Option.isEmpty(r#say));
        if (not isCommand) None
        else rows |> List.filter(r -> r#line < line and Option.nonEmpty(r#say)) |> List.last |> Option.map(r -> r#line)

    def statementRows(body: List[Yarn.Statement]): List[Row] =
        body |> List.flatMap(statement -> match statement {
            case Yarn.Statement.Say(line)        => sayRow(line) :: Nil
            case Yarn.Statement.Command(command) => commandRow(command#source#line, command#name :: command#args) :: Nil
            case Yarn.Statement.Jump(target, at) => commandRow(at#line, "jump" :: target :: Nil) :: Nil
            case Yarn.Statement.Choose(choices)  => choices |> List.flatMap(c -> sayRow(c#line) :: statementRows(c#body))
            case Yarn.Statement.If(branches, _)  => branches |> List.flatMap(b -> statementRows(b#body))
            case Yarn.Statement.Stop(_)          => Nil
            case Yarn.Statement.Set(_, _, _)     => Nil
        })

    def sayRow(line: Yarn.Line): Row = { line = line#source#line, text = line#text, say = Some(line) }

    def commandRow(at: Int32, words: List[String]): Row = { line = at, text = "<<${String.intercalate(" ", words)}>>", say = None }
}
