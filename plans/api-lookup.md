# api-lookup: engine の API を `bin/fge api` で引かせる（第 3 版・レビュー 2 の 80 点を反映）

第 3 版の変更: ①import の循環を解くため digest の読み手を新パッケージ `go/internal/apidigest`（標準ライブラリだけ）へ移す ②持ち主は「この呼びで止める・印のある Mod」だけにし、歯止め超え・記録が読めない時は今までの止め（read guard・lineRead・search-first）へ返す。印の後も Bash で全部を画面へ出す形は read guard を残す ③`cmdHookReadGuard` にも `CLAUDE_PROJECT_DIR` を渡す（`cmd_hooks.go` は 2 か所）④段 0 で確かめられても deny で実装し、弱めるのは測り 3 の後 ⑤engine 自身の settings に `Read` を足す件は外した。

第 2 版の変更: ①「engine を直す人」は cwd でなく `CLAUDE_PROJECT_DIR` 自身が `docs/api-digest/` を持つかで決める ②止める道を 1 か所（engine の .flix の持ち主を api-first 1 つ）にして 1 回の読みで止めるのは最大 1 回 ③理由は字数でも切る（3,000 字）④ファイル → Mod は見出しのパスとの完全一致 ⑤案 2 は行ごとをやめ、出力の末尾に Mod をまとめた 1 行 ⑥`allow` は使わず、`additionalContext` の確認を実装の最初の段にする。原因 C の sed の記述・manifest・engine 自身の settings・歯止めの数もそろえた。

ゲームを作る担当が engine の API を調べる時、最初から `bin/fge api` を打ち、engine の .flix を grep・sed -n・cat で直に読みに行かないようにする。
機能は道具の出力で届ける（`agents-pack/AGENTS.core.md` には書き足さない）。engine の .flix は触らない（go の道具・lint-rules・guide の文だけ）。

## 1. 起きていること（調べた結果）

スパイク 2 本の記録（直読み 19 回・22 回、api は計 3〜4 回）の原因は 3 つ。

| 原因 | 場所 | 中身 |
|---|---|---|
| A. `api <Mod>` が空振りする | `go/internal/doclookup/doclookup.go` の `API` | 字を含む行を拾う grep。`## TextDraw — …` の節の宣言行に Mod 名が無いので、見出し 1 行と説明に字を含む 1 行しか返らない。`Mod.名前` だけ `qualifiedHits` が節を見る |
| B. 他の道具の行き先がファイル | `Module`（`moduleLine`）・`bin/fge guide` の module/guide 行 | `docs/modules/ui.md:21 … （実例: templates/…/Talk.flix）` のようにファイルの場所が先頭に出る。担当はそれを cat しに行く。api への案内が出ない |
| C. hook が engine の .flix の読みを、Mod の api の答えへ案内しない | `searchfirst.go`・`searchnudge.go`（PostToolUse の案内。読んだ後で遅い）・`guards.go` の read guard・`readtargets.go` | ①`sed -n A,Bp X.flix` は `lineReadReason` が最初の 1 回だけ止める（engine の根で `refactor outline` を流した宣言の一覧を返す）。ただし 2 回目・`head`・`cat`・Read は何もせず通るので、止めた時の案内も api でなく outline/show（ゲームの根からは引けない）。②`grep -n "pub def"` は名前の形でも丸読みでもなく何もせず通る（名前の grep は refactor usages へ案内するだけ）。③read guard は 300 行超の丸読みを `refactor show/outline` の案内で止める（engine のファイルにも同じ案内で、ゲームの根の refactor は engine の索引を持たないので食い違う）。④settings の search-first の matcher は `Grep\|Bash` で Read は来ない。記録で sed が何もせず通った回があれば、索引の時間切れか引用の形が `lineReadOf` に合わなかったかを実装の最初に確かめる |

調べで見つけた別件（案 1 の前に直す）: **`digestEntries`（今は `go/internal/doclookup/names.go`。案 1 で `apidigest.Entries` へ移す）が、説明の行が backtick で始まる宣言を落とす**。
`strings.HasPrefix(parts[0], "`")` で「先頭が宣言」と決めるため、`- \`wrapWidth\` で折り返して…` のように説明が `…` で始まる宣言は説明を宣言と取り違え、`identOf` が失敗して名前の表から消える。
実測: `bin/fge guide TextDraw` は「pub 4 個」だが api-digest の節には 8 宣言ある（説明が backtick で始まる `Centered`・`wrappedSize`・`centerLeft`・`CenteredAt` が消える）。
`bin/fge guide TextDraw.wrappedSize` は「engine・このゲームの src のどちらにもありません」と言うのに、BM25 の語検索では当たる。
Mod の一覧は guide に既にある（`route.go` の `writeModList`）ので、api の Mod 対応はこの直しの上に作る。

## 2. 案 1 — `bin/fge api <Mod>` が節を丸ごと出す

### 変える物

- `apidigest.Entries`（元 `go/internal/doclookup/names.go` の `digestEntries`）: 宣言の行は「**最後の** 部分が `` `pub `` で始まる」で決める（説明の頭が backtick でも取り違えない）。
  WhyNot（コメントに残す）: 説明の先頭で宣言かどうかを決めない — `` `wrapWidth` で… `` のような説明が宣言に化ける。
- **digest の読み手を新しいパッケージ `go/internal/apidigest` に移す（標準ライブラリだけを import する）**。`hooks` から `doclookup` は import できない: `go list -deps ./internal/doclookup` に `internal/hooks` が入っており、道は `doclookup`（`index.go`）→ `stageengine`（`seed.go` が `hooks.LoadRules` を呼ぶ）→ `hooks` なので、`hooks` が `doclookup` を import すると import cycle で止まる。`apidigest` は md を読むだけで engine も `hooks` も `doclookup` も import しないので、`doclookup` と `hooks` の両方がこれを使える。
  - 移す物: `names.go` の `digestEntries`・`digestEntry`（`apidigest.Entries`・`apidigest.Entry`。doclookup の `apiNames` は薄い呼びに）。
  - 足す物: `Sections(engine) []Section`（Mod 名・相対ファイル・見出しの行・宣言の列・節の行の範囲。`docs/api-digest/*.md` を読む）・`FileMods(engine, rel) []string`（相対パスの完全一致で Mod を返す）・`Section(engine, mod)`・`Render(section, maxLines, maxChars) string`（案 1 の 60 行・宣言だけへの畳み・字数の切り）。
  - `API`（案 1）・案 2 の `DigestMods`・案 3 の hook（`APISection` の代わりに `apidigest.Render`・`apidigest.FileMods`）は全部これを使う（digest の読み手を 1 本にする）。
  - 置き場の名前は業界の語（API digest の読み手）。`go/internal/apidigest/apidigest_test.go` に `digestEntries` のテスト（backtick で始まる説明）と節・`FileMods`・`Render` のテストを移す・足す（下のテスト欄の置き場の読み替え）。
  - 本計画の下の `digestSections` は `apidigest.Sections` と読み替える。check-watch の `hooks/checkwatch.go` が今後 `doclookup` を使いたくなっても同じ循環に当たる（check-watch 側のメモへ 1 行）。
- `go/internal/doclookup/doclookup.go` の `API`（シグネチャに `all bool` を足す。呼び手は `go/cmd_doclookup.go` の `cmdAPI` と `make api` の道（mk の旧レシピ）。`cmdAPI` が `--all` を `lookupArgs` の前に抜く）:
  1. q が `^[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*$`（`route.go` の `modShapeRe` は末尾の `.` も許すが、api では許さない別の正規表現 `apiModRe`）に合い、節の見出しの Mod 名（` — ` の前）と**ちょうど**（大小を区別して）一致する節があれば、その節を出す。**この判定を `splitQualified`（`Mod.名前`）より先に見る**（`App.RemoteDebug` は `qualifiedRe` にも合う — mod=`App`・name=`RemoteDebug` — ので、先に節の一致を見ないと `App` の `RemoteDebug` という宣言を探しに行く）。節が無ければ今の順（`Mod.名前` → grep）へ。
  2. 大小違い（`api textdraw`）: 今の grep は `compileGrep` の `-i` 相当で字として当たる。節の見出しが大小を無視して 1 つに決まる時は、その節を出し、頭に `[api] 'textdraw' を TextDraw として引いた` の 1 行（2 つ以上に決まる時は節にしない）。
  3. 当たったら grep には落とさない（今は `TextDraw` が他の節の言及まで拾って 40 行を埋める）。
- 大きい節の上限と続き（最大は Scene3d 417 行・ShaderAst 267・App 247、中央値 17 行、60 行を超える節は 23）:
  1. 節が `ModMaxLines`（60 行）以内なら説明つきで全部。
  2. 超えたら**説明を落として宣言 1 行ずつ**（宣言は 1 行。1 行は 200 字で切る）。それでも 60 行を超えたら 60 行で切る。
  3. 切った時の最後の行: `[api] ほか N 個。全部は bin/fge api <Mod> --all・1 つは bin/fge api <Mod>.<名前>`。`--all` は行の上限を外す。
- 入れ子の子（`App` の下に `App.RemoteDebug`）: 親の節の末尾に `子の Mod: App.RemoteDebug（bin/fge api App.RemoteDebug）` を 1 行足す（見出しが `<Mod>.` で始まる節）。
- 当たらない時（大文字 1 語で節も grep も 0 件）: 節の見出しの Mod 名から近い物を最大 5 つ（`internal/suggest`・規約 `names.maxDistance`・`minPrefix`。`near.go` の `nearNames` と同じ物差し）。
- 出力の頭の 1 行: `[api] TextDraw — engine_world/src/TextDraw.flix（pub N 個）`。`<ENGINE>/` の前置きは付けない（担当が cat しに行く道具を作らない）。

### テスト（`go/internal/doclookup/doclookup_test.go`・`go/internal/apidigest/apidigest_test.go`。`digestEntries`・節・`FileMods`・`Render` のテストは apidigest 側）

- Mod 名ちょうどで全宣言が出る（説明の頭が backtick の宣言も）。`TextDraw` の宣言数（8）が節の `` `pub `` 行の数と一致。
- `API` が `TextDraw` で他の節の言及を返さない。
- 60 行を超える節は宣言だけに畳まれ、続きの行が出る。`--all` で全部。
- **`api App` は `App` の節**（`App.RemoteDebug` の宣言ではない）・`api App.RemoteDebug` は子の節・`api App.run` 相当の `Mod.名前` は今のまま。子の行（`App` → `App.RemoteDebug`）。
- 外れた Mod 名で近い Mod が出る。大小違いの 1 つに決まる時・2 つに決まる時。`Mod.名前` の既存のテスト（`qualifiedHits`）は変えない。
- `digestEntries`: 説明が backtick で始まる宣言が名前の表に入る（`bin/fge guide TextDraw` の pub 数が節の宣言数と一致する回帰）。
- 既存の `recall_test.go` の floor（`testdata/recall/floor.json`）が下がらない（名前が増えるので上がることはある）。

### 測り方

- 「`bin/fge api <Mod>` の返りが 3 行以下だった率」: 旧は `TextDraw`・`YarnRunner`・`UiDialog` が 1〜3 行。目標は 0。

## 3. 案 2 — 他の道具の出力の末尾に、api への案内を 1 行まとめる

**行ごとには付けない**（40 行で最大 80 個・2,000 字ほど増え、guide の `MaxChars` の `clip` の割り振りも要る。行ごとの方が効く根拠は記録に無い）。出力の最後に 1 行だけ、出てきた Mod を重なりなく最大 5 つ。

### 変える物

- `DigestMods(engine) map[string]string`（Mod 名 → 節のファイル。案 1 の `apidigest.Sections` から作る。`doclookup.go`）。
- `apiFooter(text []string, mods, max=5) string`（`doclookup.go`）:
  - 出た行の本文から `[A-Z][A-Za-z0-9]*(\.[A-Z][A-Za-z0-9]*)*` を出てくる順に取り、`Mod.名前` の `.名前` は落とし、`mods` にある物だけ。重複なし・最大 5。
  - module の行は `→` の右側だけ見る。`（実例: …）` の中は見ない（`templates/…/Page.flix` の `Page` を Mod と取り違えない）。
  - 返りは `[module] 型・引数: bin/fge api UiDialog・UiTypewriter・TextDraw（上の表のファイルは開かない）`。本文に既に `bin/fge api` がある行ばかりの時・Mod が 0 の時は空。
- `Module`（`doclookup.go`）: 当たりを書いた後に `apiFooter` を 1 行（上限 40 行の外）。行の形（`file:行  本文`）は変えない（`make module` と互換）。
- `bin/fge guide` の `writeHits`（`guide.go`）: kind が module・guide・doc の当たりに同じ `apiFooter`（kind は `[guide]`）。`clip`・`MaxChars` には触らない。guide の api の `apiGroup` 行には重ねて出さない。`searcher` が `DigestMods` を 1 回だけ持つ。
- guide の Mod 一覧（`writeModList`）の末尾は今 `outlineHint`・`bodyHint`（refactor。ゲームの根からは引けない）なので、api の根を向くよう `全部の宣言: bin/fge api <Mod>` を先頭に足す。
- 規約: `bin/lint-rules/docsearch.json` の `messages` に `apiFooter`（書式）を足し、`rules.go` の必須鍵へ足す（鍵が欠けたら名指しで止まる）。
- ゲームの根の `refactor show <engine の名前>` が「索引にありません」と言う所（`go/cmd_refactor_trees.go` の `rootStatus` の周り）: `Mod.名前` の Mod が `DigestMods` にあれば `engine の名前は bin/fge api <Mod.名前>` を 1 行足す。refactor 側の変更なので**案 2 の最後**（後回しでも案 2 の本体は成り立つ）。

### テスト

- `apiFooter`: `Flex（wrappedText）/ TextDraw（wrappedSize）` から Flex・TextDraw・`（実例: templates/x/src/Page.flix）` の Page は出ない・未知の語は出ない・最大 5・重ならない・`bin/fge api` が既にある時は空。
- `Module`: 小さい `docs/modules` と digest（`testdata`）で、末尾に 1 行・0 件で無し・40 行上限は footer で増えない・行の形が変わらない。
- `guide`: module 行・guide 行の当たりの後に 1 行・`apiGroup` と重ならない。
- `refactor show` の外れで engine の Mod の時だけ 1 行足る（`cmd_refactor_trees_test.go`）。

### 測り方

- 「最初の engine の直読みより前に api を引いたか」（旧は 2 本とも直読みが先）。まとめ 1 行で足りなければ（記録で、footer の後も module 行のファイルを開いた回が多い）、行ごとの付けへ広げる。

## 4. 案 3 — hook: engine の .flix を読もうとしたら、その Mod の api の節を返す

### 方針（止めるか通すか）

**止める（deny）。答えを理由に入れて返し、同じ Mod の 2 回目は通す。** 理由:
- 今の `searchfirst.go` が同じ作り（最初の 1 回だけ止め、答えを理由に載せ、「もう一度流せば通る」）。`searchnudge`（PostToolUse の案内）は読んだ後に出るので手数が減らず、2 本の記録でも効かなかった。
- 節は md を読むだけで速い（refactor の索引を待たない）。止めた回の返りが欲しい答え（宣言・型・説明）になる。外れた時（private の関数・本文が要る）は同じ読みをもう一度流せば通る（代償は 1 手）。
- **通す形にする案（`permissionDecision: allow`）は使わない**: allow は Claude Code の許可の確認を飛ばして Bash を流す形で、hook が許可の仕組みを弱める。理由は人に見せる物でモデルへ届く保証も無い。代わりに、決定を返さず `hookSpecificOutput.additionalContext`（PreToolUse）を返す形で deny を弱められるか、**実装の最初の段で Claude Code の hooks の文書（今の版の PreToolUse の出力）を確かめる**。確かめられなければ deny のまま。

### 持ち主を 1 か所で決める（1 回の読みで止めるのは最大 1 回）

今は、engine の .flix の `sed -n A,Bp` を `lineReadReason`、名前の grep を search-first の本線、300 行超の丸読みを read guard が別々に止めるので、api-first を足すと 1 回の読みが 3 回止まり、「もう一度流せば通る」が嘘になる（read guard は 2 回目に通す道も無い）。
→ 新しい関数 `engineOwner(p Payload, projectDir string) ownerVerdict`（`go/internal/hooks/apifirst.go`）を 1 つ作り、**api-first を engine の .flix の持ち主**にする。`hook-search-first` と `hook-read-guard` は別のプロセスで同じ呼びに並んで走るので、**両方が同じ `engineOwner`（記録を読む所まで含めて同じ関数）を呼ぶ**（片方だけ印を見て食い違わないように）。

| 呼びの対象 | 持ち主 | 他の止め |
|---|---|---|
| ゲームの根のセッション（下の判定）で、digest に節がある engine の .flix を名指す Read・grep・rg・cat・head・tail・sed・awk・less・bat のうち、**api-first がこの呼びで止める**（印の無い Mod）か、**この Mod をもう止めた**（記録に印がある）呼び | api-first が持つ（止める回は deny・印のある Mod の 2 回目は通す） | read guard の何もせず通るは書き分ける: **①api-first が止める回は read guard・`lineReadReason`・search-first の名前の grep を全部何もせず通る**（`RunSearchFirst` は api-first の後で `return 0`・`RunReadGuard` は `continue`）。**②印の後（2 回目以降）は Read（offset/limit）だけ read guard を何もせず通る**。Bash で画面へ出す形（`cat`・`head -n 大`・`less`・`bat`・`sed -n` の範囲が `maxRangeLines`＝150 行を超える物。`BroadReadTargets` の形）は read guard が今まで通り止める（`lineReadReason` と名前の grep は印の後は何も言わない） |
| 持ち主なし: 歯止め（異なる Mod 6 個）を超えた時・**記録が読めない時**（`markInTranscript` の readable=false）・payload が壊れている時・環境変数が空の時・engine を直すセッション・digest に節が無いファイル・ゲームの src・templates・フォルダ指定の検索 | 今まで通り（lineRead・search-first・read guard） | 変えない（7 個目の Mod の 300 行超の `cat` は read guard が止める） |

- `RunSearchFirst`（`searchfirst.go`）は `engineOwner` を最初に呼ぶ。結果が空でなければ api-first の判定をして**必ず `return 0`**。
- `RunReadGuard`（`guards.go`）は `cands` のループの先頭で、同じ `engineOwner` を呼び、**api-first が止める回は全部 `continue`・印の後は Read の file_path だけ `continue`**（Bash の `BroadReadTargets` の形は `continue` しない。表と同じ）。これで read guard が engine のファイルに refactor を勧める食い違いも消える。
  WhyNot（コメント）: 300 行超の engine のファイルを Read の offset/limit で勧める道は残さない — api の節が先に答えを返し、本文が要る時は同じ読みが通るため。
- **失う物（1 行）**: 名前の grep が engine のファイルを名指す時、今は engine の根で `refactor usages` が流れて呼び手まで返っていたが、api の節（宣言だけ）に替わると呼び手の情報は消える。ゲームの担当には宣言で足りるはずなので許す。
- 印の後の Read の丸読み（Read の既定は 2,000 行）は通るので、量は測りに「印の後の丸読みの行数」として足す（多ければ、印の後も Read の 300 行超を read guard に戻す）。

### 判定の材料

1. **engine を直す人は `CLAUDE_PROJECT_DIR` で決める（payload の cwd では決めない）**。ゲームの担当が `cd $ENGINE && bin/fge refactor …` を流すと Bash の cwd が engine の根に残り、cwd で見ると以後の読みが全部「engine の人」になる。`CLAUDE_PROJECT_DIR` 自身が `docs/api-digest/` を持つ（= そのセッションの根が engine の checkout・worktree・engine の根から開いた `templates/*`）なら**何もしない**。
   - `go/cmd_hooks.go` の `cmdHookSearchFirst` が `os.Getenv("CLAUDE_PROJECT_DIR")` を `RunSearchFirst` に新しい引数 `projectDir` で渡す（`c.root` は `GameRoot` が payload のファイルのパスからも根を探すので、engine のファイルを読んだだけで根が engine に変わりうる。決めに使わない）。環境変数が空なら何もしない。
   - 当たるのは「根がゲームか workspace で、読む先が別の engine の checkout」の時だけ。engine 自身の `.claude/settings.json` は `Grep|Bash` のまま触らない（Read は来ないので api-first の判定も走らない。Grep・Bash では `projectDir` が digest を持つので何もしない）。
2. **対象のファイル**: Read の `tool_input.file_path`・Grep の `path`（.flix を名指す時）・Bash の各区間（`cd` を追い、`runnableShell`・`shellSegments`・`shellWords`・`resolveDir`。`lineReadOf` と同じ流儀）の `grep egrep rg cat head tail sed awk less more bat` の引数のうち `.flix` で終わる物を絶対パスに。`$ENGINE` などの変数・glob は見ない（解けない物は通す）。
3. **engine の根**: ファイルから上へたどって `docs/api-digest/` を持つ最初のフォルダ（最大 8 段）。無ければ通す。
4. **ファイル → Mod は完全一致**: 根からの相対パス（`engine_world/src/TextDraw.flix`）が、digest の見出し `## <Mod> — \`<相対パス>\`` のパスと**ちょうど**一致する節の Mod（`apidigest.FileMods(engineRoot, rel)`）。末尾の一致は使わない（`Draw.flix` が `TextDraw.flix` に当たるため）。1 ファイルに複数の Mod なら最大 3。節が無いファイルは持ち主なし（通常の止めへ）。

### 止める・通す・印

- 印は記録（`agentTranscript(payload)`）に `[fge api: <Mod>]` があるか（`markInTranscript` を、`]` まで含めた文字列で探す。`App` が `App.RemoteDebug` と混ざらない）。記録が読めなければ通す。サブエージェントは自分の記録。
- **歯止め**: 記録に出てくる `[fge api: <Mod>]` の**異なる Mod の数**が `apiFirst.maxDenies`（**6**。本文・規約・テストで同じ数）に達したら止めずに通す。数える関数 `distinctMarks(path, regexp) int`（`searchfirst.go` の隣）を新しく作る。tool_result と表示用で同じ理由が 2 回入っても Mod の集合で数えるので倍にならない。テストは実物の記録の形（理由が 2 か所に入る）で作る。
- **理由の中身と字数**: `[fge api: TextDraw] TextDraw は engine の物（engine_world/src/TextDraw.flix）。型と引数:` + `apidigest.Render` の出力 + `本文が要るなら同じ読みをもう一度流せば通る（止めるのはこの Mod の最初の 1 回だけ）。1 つの宣言は bin/fge api <Mod>.<名前>`。
  **字数でも切る**: 理由の全体を `apiFirst.maxChars`（**3,000 字**）以内にする。順に ①節を `ModMaxLines` 行 ②超えたら説明を落とした宣言 1 行ずつ（1 行 200 字）③まだ超えたら宣言の名前だけ + `bin/fge api <Mod>`。1 ファイルに複数 Mod の時は字数を Mod の数で割る。check-fix-hints が 2,500 字で切ったのと同じ考え。
- **同時に 2 回の止め**: 1 つの Bash に複数の engine ファイルがあれば、印の無い Mod をまとめて 1 回の理由に入れる（止めは 1 回）。

### 変える物（まとめ）

- `go/internal/apidigest`（新・案 1 で作る）: 上の通り。`hooks` と `doclookup` が import する。
- `go/internal/hooks/apifirst.go`（新）: `engineOwner`・`apiFirstReason`・`distinctMarks`。
- `go/internal/hooks/searchfirst.go`: `RunSearchFirst(out, root, projectDir, fallback, in)` の先頭で呼ぶ（シグネチャが変わるので `searchfirst_test.go` の既存の呼びも全部直る）。`go/internal/hooks/guards.go`: `RunReadGuard(errOut, root, projectDir, fallback, in)` も同じ形に変え、持ち主の呼びだけ `continue`（`guards_test.go` の既存の呼びも直る）。
- `go/cmd_hooks.go`: **2 か所**（`cmdHookSearchFirst` と `cmdHookReadGuard` が `os.Getenv("CLAUDE_PROJECT_DIR")` を渡す）。register の行は足さない。
- `go/internal/doclookup`: `API` は `apidigest` の節を使う（案 1）。`hooks` は `doclookup` を import しない。
- `go/internal/hooks/rules.go`・`bin/lint-rules/hooks.json`: `ApiFirst`（`maxLines`・`maxChars`・`maxDenies`・`message`。`note` に「何を・なぜ」）。必須でない（古い hooks.json は動かす）。
- 配り: `agents-pack/settings.json`・`agents-pack/workspace/settings.json` の PreToolUse の `hook-search-first` の matcher を `Grep|Bash` → `Read|Grep|Bash` に。**engine 自身の `.claude/settings.json` には `Read` を足さない**（`projectDir` が `docs/api-digest/` を持つので api-first は何もせず、足すと engine のセッションの Read のたびに hook のプロセスが 1 本（数十 ms）増えるだけ）。配りの検査は engine 自身の settings を対象から外す。`agents-pack/codex-hooks.json` に search-first は無いので触らない。（`agents-pack/manifest.json` は無いので計画から外した。）

### テスト（`go/internal/hooks/apifirst_test.go`・`searchfirst_test.go`・`guards_test.go`。偽の engine と記録を `t.TempDir()` に作る）

- Read・`grep -n "pub def" X.flix`・`sed -n 17,60p X.flix`・`cat X.flix`・`head -n 40 X.flix` が最初の 1 回は deny で、理由に節の宣言が入る（`CLAUDE_PROJECT_DIR` がゲーム）。
- **止めは 1 回だけ**: api-first で止めた後の同じ `sed -n` は 2 回目で通る（`lineReadReason` が重ねて止めない）。同じ Mod の Read（offset/limit）は 300 行超の偽の engine ファイルでも通る。**印の後の `sed -n` は 150 行以下の範囲なら通り、それより長い範囲は read guard が止める**。名前の grep が engine のファイルを名指す時も 1 回だけ。
- **持ち主なしへ返す**: 異なる Mod が 6 個に達した後の 7 個目の Mod の 300 行超の `cat` は read guard が止める・記録が読めない時の 300 行超の `cat` も read guard が止める・同じ時の `sed -n` は lineRead が、名前の grep は search-first が今まで通り止める。
- **印のある Mod の 2 回目**: Read の offset/limit と 150 行以下の `sed -n` は通り、150 行を超える `sed -n`・`cat`・`head -n 大` は read guard が止める。
- `hook-read-guard` と `hook-search-first` が同じ記録で同じ判定をする（`engineOwner` を両方が呼ぶ）。
- 同じ Mod の 2 回目（印あり）は通る・別の Mod は止まる・`[fge api: App]` の印だけでは `App.RemoteDebug` は止まる。
- **`CLAUDE_PROJECT_DIR` が engine（`docs/api-digest/` を持つ）なら何もしない**。cwd が engine の根でも `CLAUDE_PROJECT_DIR` がゲームなら止まる（`cd $ENGINE` の後の読み）。環境変数が空なら何もしない。
- `Draw.flix` が `TextDraw.flix` に当たらない（完全一致）。節が無いファイル・`$ENGINE` を含むパス・.md や .json は持ち主なしで通常の止めへ。
- 相対パス・`cd <dir> && cat …`・`cat A.flix B.flix`（2 Mod とも 1 回の理由）・パイプの先。
- 字数: 大きい節（Scene3d 相当の偽の節）・複数 Mod で理由が `maxChars` 以内。
- 異なる Mod が 6 に達したら 7 個目は通る・同じ理由が記録に 2 回入っても数が倍にならない。記録が読めない・payload が壊れている時は通る。サブエージェントの記録で別に数える。
- 配り: `agents-pack` の 2 つの settings の matcher に `Read` が入っている・engine 自身の `.claude/settings.json` は検査の対象外（既存の hooks の設定の検査へ）。

### 測り方（次のスパイク。**同じお題を 2 本流す**。記録の道具の呼びを時系列に数える）

直読みの数え方を 1 つに固める（Grep の path・Read・Bash の grep/rg/cat/head/tail/sed/awk の引数が engine の .flix）。固め方は `go/` に小さな関数か `bin/fge` の読み取り専用の口にして、**旧 2 本の記録にも同じ物差しで流して旧の数字をそろえる**（19・22 を再現できるか確かめる）。

1. 最初の直読みより前に api を引いたか（旧は 2 本とも直読みが先）。
2. 直読みの回数（旧 19・22）。止められた後の同じ読み（外れ）を除いて 5 以下。
3. 止めた後の行動: `[fge api: ` の直後の呼びが同じファイルの読み（外れ）か、api か別の作業か。止めた回の 5 割超が同じ読みなら、deny をやめて `additionalContext` か 1 行の案内に倒す。
4. api の呼びの数（旧 3〜4）。
5. 印の後の丸読みの行数（Read の既定 2,000 行まで通るため）。

## 5. 順番と分け方

0. **最初の段（コードの前）**: PreToolUse の `additionalContext` が今の Claude Code で使えるかを hooks の文書で確かめ、メモに書く。**確かめられた時も、段 0 では方針を変えず deny で実装する**（`additionalContext` へ弱めるのは測り 3 の後。段 0 の結果で計画を作り直さない・段 0 で止まらない）。確かめられなければ deny のまま。記録で `sed -n` が何もせず通った訳（時間切れか引用の形か）も確かめる。
1. `digestEntries` の直し + `digestSections` + `API` の Mod 節（案 1）。ここまでで `api TextDraw` が答えを返す。
2. 案 2（`DigestMods`・`apiFooter`・module/guide・規約の鍵）。`refactor show` の 1 行は最後。
3. 案 3（`engineOwner`・api-first・search-first と read guard の譲り・settings の配り）。案 1 の `apidigest` の `Render` を理由に使うので 1 の後。
4. 入れたら、同じお題でスパイクを 2 本（`plans/engine-bench*.md` の流儀）。

go を回す担当は同時に 1 人。案 1・2 は `go/internal/doclookup`、案 3 は `go/internal/hooks`（と `go/cmd_hooks.go`）。go test は絞って 1 本ずつ（全量はリリース直前だけ）。

### `plans/check-watch.md` との重なり

check-watch は PostToolUse の hook（`hook-check-watch`・指紋と裏の check）と SessionEnd を足し、`agents-pack/settings.json`・`agents-pack/workspace/settings.json`・`bin/lint-rules/hooks.json`・`go/internal/hooks/rules.go`・`go/cmd_hooks.go` を触る。api-lookup は同じファイルの**別の場所**（PreToolUse の matcher 1 行・`ApiFirst` の欄・`RunSearchFirst`・`RunReadGuard` の引数・register は増やさない）。
- **順番は check-watch の計画（§4）と同じ**: api-lookup を先に入れ、check-watch の settings・`rules.go`・`cmd_hooks.go` の段はその後（コードの前半の `checkwatch/` パッケージ・`heavy`・`launcher` は重ならないので並べてよい）。
- api-lookup は register の行を足さない（`hook-search-first` の中で呼ぶ）ので、`cmd_hooks.go` の変更は `cmdHookSearchFirst` と `cmdHookReadGuard` が `projectDir` を渡す **2 か所**。check-watch の register とは隣り合わない（重なりの判断は変わらない）。api-lookup は新しいパッケージ `go/internal/apidigest` を作るが、check-watch の `internal/checkwatch` とは別で重ならない。
- `hooks.json` と `rules.go` は末尾の追加どうし（`apiFirst` と `checkWatch`）。どちらかを先に main に入れてからもう一方の worktree を切る（`make worktree-seed`）か、同時なら競合を手で解く。`hooks_test.go` の配りの検査は assert を別に足す。
- 同じ呼びに PostToolUse の check-watch（指紋）が当たっても、api-first は PreToolUse の deny で、check-watch は止めない。engine の .flix を Read する呼びが deny で終わった時は PostToolUse は来ない（指紋の更新は次の呼びで足りる）。

## 6. おまけ（後回しの候補）

- **ゲームのフォルダから engine の名前を `refactor show` で引く**: 今は engine の根へ `cd` して `bin/fge refactor outline/usages` を流す。ゲームの根の refactor は engine の索引を持たない（`cmd_refactor_trees.go` の「ソースツリー」は engine を直す側の仕組み）。
  案: 外れた時に engine の根の refactor へ回す（`--engine` の根は `lookupEngine` が分かる）。engine の索引を作る時間・ゲームが engine を編集できる道を作らないか（読むだけの口に限る）の確認が要るので、計画に入れず別件。
- **音の台本（`.snd.star`・chip.json）の見本をゲームから引ける所に置く**: `go/internal/snd/spec.go` の spec の書き方・`bin/fge snd ops` の一覧はあるが、見本の台本はゲームの根から辿れない。案: `bin/fge snd ops` の出力の末尾に、見本 1 本（engine の `templates/*/atelier/*.snd.*` の中の短い 1 本）の中身を載せる。見本を選ぶ・配る（`stage-engine.json`）所の判断が要る。


## 7. 決めきれなかった点

1. `maxDenies`（6）・`maxChars`（3,000）は勘。スパイクの測り 3 と記録の字数で決め直す。
2. deny を `additionalContext` に弱める道（段 0 で確認しても deny で実装し、弱めるのは測り 3 の後）。
3. 印の後の Read の丸読み（2,000 行まで）は通す。量は測り 5 で見て、多ければ read guard の 300 行を戻す。
4. engine の根から開く `templates/*` の担当（`CLAUDE_PROJECT_DIR` が digest を持つ）には api-first が出ない。
5. 行ごとの hint に広げるかは測りの後。
