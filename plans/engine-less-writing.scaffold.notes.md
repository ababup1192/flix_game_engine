# Doc scaffold（5）引き継ぎメモ

## 作った物（worktree doc-scaffold・未 commit）
- `bin/fge doc new <名前> 'key:型=default[min,max]@label' …`。Go: go/internal/docscaffold（spec.go 表の読み・gen.go .flix 生成・res.go Res への 3 行・run.go 入口）と go/cmd_doc.go。gates.json の go 表の「検査・生成…」の束へ prefix 2 つ足した。
- 書く物は src/doc/<Name>Doc.flix（O_EXCL・上書きしない）と src/Res.flix の 3 行だけ。JSON・schema は bin/fge task doc-schema（M0 の writeMissingDocs ::: writeSchemas）。java は起こさない。
- Res の 3 か所（型の欄・defaults の record の末尾・docRows の List#{ の末尾）のどれかが読めない時は、何も書かず標準出力へ 3 行と次の 1 手を出して終了コード 1。
- JSON の頭（mygame）は src/doc/*Doc.flix の既存の doc = "assets/<頭>.<id>.json" で一番多い物（無ければ mygame・--prefix で上書き）。

## 決めた所
- 欄の表の文法: default は = の後（"…" で囲めば [ と @ を含められる）・範囲は [min,max]・見出しは @label。textList の default は ; 区切り・rgb は r,g,b・vec2 は x,y・hex は #rrggbb。省いた default は型ごとの空（0・""・false・白）。
- group（タブ）は付けない（欄の表に入れていない。手書き）。
- 予約語は flix-reserved.json がゲームへ配られないので Go に写しを持つ。食い違いは reserved_test.go が engine の木で見る。

## 確かめた
- go test ./internal/docscaffold 緑。DOC_SCAFFOLD_CHECK=1 で雛形 game-starter の写し（templates/_doc-scaffold-check）へ doc new して ../../bin/fge check OK。手で game-starter-3d にも流して check OK（Res の形が違っても入る）。壊した .flix は check が落ちる（検査が本物）。
- 雛形の check は M0 の口を使わない（DocSpec の既存の口だけ）ので公開版 engine で通る。

## 残り
- bin/fge-go の作り直しは未実施（go build で別の場所に作って確かめた）。親が make go-build か fge-go を。
- docs は docs/modules/data.md の DocField の次に 1 行。
