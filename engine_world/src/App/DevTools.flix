// App.DevTools — 開発の道具の組（App.DevTools の型）を作る口。Bevy の bevy_dev_tools と同じ考えで、App は渡された組の道具だけを動かし、
// 組が「無し」なら道具のコードへ呼び出しが届かない。中身（ループが呼ぶフックの組）は App.Internal.DevTools。
pub mod App.DevTools {

    /// 道具なしの組。命令口・flow の記録・ゲームの名簿・ヒッチの見張り・Doc の保存検知・F8 の注釈の書き出しのどれも動かさず、
    /// 環境変数も読まない（いつも先頭の始まり）。開発の道具を持たない配る版の起動で `App.launchWithDevTools` へ渡す（ブラウザ版は browser）。
    /// withDebug が真なら F8 で止めて巻き戻せるが、囲んだ注釈は書き出さない。
    pub def none(): App.DevTools[w, {}] =
        App.DevToolsFactory.DevToolsFactory(_ -> App.Internal.DevTools.none())

    /// ブラウザ版の組。道具なし（none）と同じだが、URL のクエリ（鍵と値の並び・デコード済み）を始まりとして読む:
    /// 最初の鍵が始まりの名前、その鍵と値も含めた全部の鍵と値が引数（`?talk=Lair&line=46` → 始まり talk、引数 talk=Lair line=46）。
    /// 頁が使う鍵（pageQueryKeys と、この版だけの legacyPageQueryKeys）は外す。外した後に何も無ければ先頭の始まり。
    /// 始まりを組めない時（知らない名前・引数の誤り）は止めずに先頭の始まりで開き、訳を console へ出す。
    pub def browser(pairs: List[(String, String)]): App.DevTools[w, {}] =
        App.DevToolsFactory.DevToolsFactory(_ -> App.Internal.DevTools.browserOf(startOfQuery(pairs)))

    /// ブラウザ版の組に VirtualPad プリセット切替コールバックを足した物。
    pub def browserWithTouch(pairs: List[(String, String)], setPreset: String -> Unit \ IO): App.DevTools[w, {}] =
        App.DevToolsFactory.DevToolsFactory(app -> App.Internal.DevTools.browserWithTouch(app, startOfQuery(pairs), setPreset))

    /// ブラウザ版の組（browser）に、頁へ 1 秒ごとの要約（fps の元になる F3 の数・World の 1 行）を渡し、頁が受けた RemoteDebug の要求を実行する口を足した物。
    /// 開発の機械から実機の頁を測るための組で、配る版には入れない: `bin/fge export-web --telemetry` が WebMain の入口の呼び先をこれに書き換えた時だけ使う（docs/live-device.md）。
    // WhyNot: browser の中で実行時の旗から選ばない — 閉包の class は new に届かなければ TeaVM が入れないので、選ぶ分岐があると配る版の wasm にも入る。
    pub def browserWithTelemetry(pairs: List[(String, String)], port: App.Internal.DevTools.TelemetryPort): App.DevTools[w, {}] =
        App.DevToolsFactory.DevToolsFactory(app -> App.Internal.DevTools.telemetryOf(app, startOfQuery(pairs), port))

    /// browserWithTelemetry に VirtualPad プリセット切替コールバックを足した物。
    pub def browserWithTelemetryAndTouch(pairs: List[(String, String)], port: App.Internal.DevTools.TelemetryPort, setPreset: String -> Unit \ IO): App.DevTools[w, {}] =
        App.DevToolsFactory.DevToolsFactory(app -> App.Internal.DevTools.telemetryOfWithTouch(app, startOfQuery(pairs), port, setPreset))

    /// URL のクエリを始まりの名前と引数に変える（browser の読み方）。頁が使う鍵と、名前の無い鍵を外し、残りが無ければ None。
    /// 同じ鍵が 2 つあれば後の値。
    pub def startOfQuery(pairs: List[(String, String)]): Option[(String, Map[String, String])] =
        let pageKeys = Set.union(pageQueryKeys(), legacyPageQueryKeys());
        let kept = List.filter(pair -> { let (key, _) = pair; not String.isEmpty(key) and not Set.memberOf(key, pageKeys) }, pairs);
        List.head(kept) |> Option.map(first -> (fst(first), List.toMap(kept)))

    // WhyNot: fge-web.js の側で外さない — 外す一覧を Flix のテストで確かめられる所に 1 つだけ置く。
    // WhyNot: sw を fge の語だけにしない — 壊れた Service Worker から抜け出す口で、遊ぶ人の端末に残る前の版の sw.js は ?sw=0 しか読めない。
    /// ブラウザ版の頁（fge-web.js）が自分で読む URL の鍵。始まりの引数に混ぜない。頁の旗は全部 ?fge=<語>,<語>,… に並ぶ（docs/web-export.md の「頁の旗」）。
    pub def pageQueryKeys(): Set[String] = Set#{"fge", "sw"}

    /// 頁が ?fge= の前に読んでいた鍵。頁はこの版のあいだ読んで console に ?fge= の書き方を知らせるので、始まりの引数に混ぜない（次の版で外し、始まりの名前に戻る）。
    pub def legacyPageQueryKeys(): Set[String] =
        Set#{"fps", "backend", "net", "input", "orientation", "size", "glcheck", "loadtime", "capture",
             "deferred", "usedAssets", "webgpuFail"}

    /// デスクトップの道具の組。env は入口の頭で読んだ環境変数の表（ProcessEnv.snapshot()。DEBUG_HTTP_PORT・FLOW_RECORD・START を読む）。
    /// 記録と保存検知は App の withDebug が真の時だけ、命令口とヒッチの見張りはさらに view か debugView がある時だけ動く。START はいつも効く。
    pub def desktop(env: Map[String, String]): App.DevTools[w, Platform.Annotation] =
        App.desktopTools(env, None)
}
