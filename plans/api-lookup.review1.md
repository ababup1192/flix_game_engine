# api-lookup レビュー 1

点: **74 / 100**（案 1 はほぼこのまま入れられる。案 3 の判定の材料と、止める道が重なる所に穴がある。案 2 は字数の設計を変えたい）

確かめた物: `go/internal/doclookup/{names,doclookup,route,guide,rules}.go`・`go/cmd_doclookup.go`・`go/internal/hooks/{searchfirst,searchnudge,guards,readtargets}.go`・`bin/lint-rules/hooks.json`・`agents-pack/settings.json`・`agents-pack/workspace/settings.json`・`.claude/settings.json`・`docs/api-digest/*.md`。
`plans/check-watch.md` はまだ無いので、重なりは見ていない。

## 1. 事実の確認

| 主張 | 判定 |
|---|---|
| `digestEntries` は `parts[0]` が backtick で始まると、その行を宣言と取り違える | **正しい**。TextDraw の節は 8 宣言（`Centered`・`width`・`size`・`wrappedSize`・`centerLeft`・`centered`・`CenteredAt`・`centeredAt`）。説明が `` ` `` で始まる 4 つ（`Centered`・`wrappedSize`・`centerLeft`・`CenteredAt`）が落ちて「pub 4 個」になる。計画の「6 宣言以上」は 8 に直す |
| 直し方「最後の部分が `` `pub `` で始まる」 | 妥当。digest の 2 行目以降で `` `pub `` で始まらない物は 0 本。説明の無い 1 行の宣言（`` - `pub def …` ``）も parts が 1 つなので崩れない |
| `API` は字の grep で、`Mod.名前` だけ `qualifiedHits` が節を見る | 正しい |
| 節は 283・最大は Scene3d 417・ShaderAst 267・App 247 行 | 正しい（中央値は 17 行。60 行を超える節は 23） |
| search-first の matcher は `Grep\|Bash` で Read が来ない | 正しい（2 本の settings とも） |
| 原因 C「`sed -n 1,60p` は何もせず通る」 | **一部違う**。`lineReadReason` は `sed -n A,Bp X.flix` を拾い、`projectRootOf(file)` が engine の根（`flix.toml`・`bin/fge` がある）になるので、engine の根で `refactor outline` を流して最初の 1 回は止める（索引が間に合わなければ案内だけで止める）。何もせず通るになるのは 2 回目からと、`head`・`cat`・Read。記録で sed が何もせず通っていたなら、索引の時間切れか、引用の形が `lineReadOf` に合わなかったかを確かめてから書く |
| `modShapeRe` と同じ形 | 少し違う。`route.go` の `modShapeRe` は末尾の `.` を許す。合わせるか、別の正規表現だと書く |
| `agents-pack/manifest.json` | 無い。「あれば直す」の行は消してよい |
| engine 自体の `.claude/settings.json` | 計画に出てこない。ここにも `hook-search-first`（`Grep\|Bash`）が入っている。`RunSearchFirst` に足す判定は engine の根のセッションでも走るので、下の 2-1 の除外が要る |

## 2. 案 3（hook の deny）の穴

deny を選んだこと自体は妥当（search-first が同じ作りで、止めた回の返りがそのまま答えになるので手数が増えにくい）。直してほしいのは判定の材料と、止める道の重なり。

### 2-1. 「engine を直す人」を `cwd` で決めると穴が開く（重い）

ゲームの担当が `cd $ENGINE && bin/fge refactor outline …` を一度流すと（今の read guard の message も、計画 §6 の案もこの形へ誘う）、Bash の cwd が engine の根に残る。それ以降の読みは全部「engine の人」として通ってしまう。
→ 判定は payload の `cwd` ではなく、`RunSearchFirst` が受け取る `root`（`CLAUDE_PROJECT_DIR`）で行う。「root 自身が `docs/api-digest/` を持つ（root が engine の checkout）なら当てない」にすると、engine の根・worktree（自分の digest を持つ）・`templates/*`（root は engine の根）の 3 つが 1 行で外れ、`projectRootOf` の深さにも頼らない。workspace の時は root が workspace なので当たる。テストに「cwd が engine の根でも root がゲームなら止まる」を足す。

### 2-2. 1 つの読みが 3 回止まる（重い）

`apiFirstReason` を `lineReadReason` の前に置くと、`sed -n 17,60p <engine>/TextDraw.flix` は
1 回目 api-first で止まる → 2 回目は `lineReadMark` が無いので lineRead が止める → 3 回目でやっと通る。
Grep の名前の検索も同じで、api-first の後に search-first がもう一度止める。「同じ読みをもう一度流せば通る」という理由の文が嘘になる。
→ 対象のファイルが「digest に節がある engine のファイル」なら、api-first が当たらなかった時（印あり・歯止め超え）も `lineReadReason` と名前の grep の止めを飛ばす、と決める。テストに「api-first の後の同じ sed は 2 回目で通る」を足す。

### 2-3. read guard との二重は「まず通して見る」ではなく今決める

`readGuard.message` は `bin/fge refactor show / outline {path}` を勧めている。計画自身が「ゲームの根の refactor は engine の索引を持たない」と書いているので、engine のファイルに対しては今もう食い違っている。read guard は exit 2 でいつも止める（2 回目に通す道が無い）ので、300 行を超える engine の .flix（Scene3d など）に api-first の「もう一度流せば通る」を出すと、2 回目も read guard で止まる。
→ `RunReadGuard` で「root がゲーム・digest に節がある engine のファイル」は api-first に任せて `continue` する（計画 7-3 をここで閉じる）。read guard を残すなら、api-first の理由の文を「300 行を超えるファイルは Read の offset/limit で」に変える。

### 2-4. 理由の字数の上限が行数しかない

digest の宣言は 1 行が 200〜400 字の物がある（Scene3d・ShaderAst）。60 行 × 最大 3 Mod × 歯止め 6 回だと、記録へ数万字入る。check-fix-hints が 2,500 字で切ったのと同じく、**理由は字数で切る**（例: 1 回 3,000 字・1 ファイルで複数 Mod の時は見出しと宣言の名前だけ）。`hooks.json` の `apiFirst` に `maxChars` を足す。

### 2-5. 細かい所

- ファイル → Mod は「末尾が一致」だと `Draw.flix` が `TextDraw.flix` に当たる。engine の根が分かっているので、根からの相対パスがちょうど一致する物で引く。
- 歯止めの数が本文 6・テスト「7 個を超えたら」で食い違う。`markInTranscript` は有る無ししか返さないので数える関数が新しく要る。記録の JSONL に同じ理由が 2 回入る（tool_result と表示用など）なら数が倍になるので、テストは実物の記録の形で作る。
- 印 `[fge api: App]` は `]` まで含めて探す（`App.RemoteDebug` と混ざらないように）とテストに書く。
- 計画 7-2 の `permissionDecision: "allow"` + 理由は**使わない方がよい**。allow は Claude Code の許可の確認（permission prompt）を飛ばして Bash をそのまま流すので、hook が許可の仕組みを弱めることになる。また allow の理由は人に見せる物で、モデルへ届く保証が無いと理解している。通す形にするなら、決定を返さずに `hookSpecificOutput.additionalContext` を返す形（PreToolUse で使えるかは版による。私には確かでない。実装の前に今の Claude Code の hooks の文書で確かめる）。確かめられなければ deny のまま、が計画の書き方で良い。
- deny の理由はモデルへ届く（search-first で実績あり）。前提は合っている。

## 3. 案 1

- `modSection` は 4 本目の digest の読み手になる（`digestEntries`・`qualifiedHits`・`DigestMods`・hook の見出しの走査）。`digestEntries` を直すなら、節の取り出しもそれの上に作り（`digestSections` を 1 つ）、`DigestMods` と hook はそれを使う。hooks から doclookup を import してよいか（今の hooks は explainerror などだけ）を一言決める。
- 大文字小文字: `api textdraw` は今の grep では当たる（`compileGrep` が -i 相当か要確認）。節の一致を大小を問わず 1 つに決まる時は当てるかを決める。
- `App.RemoteDebug` は `qualifiedRe` にも合う（mod=App・name=RemoteDebug）。「節の一致を先に見る」と順番を明記し、テストを足す。
- `API` に `all bool` を足すと呼び手（`cmdAPI` と make api）が変わる、と書いておく。

## 4. 案 2（`→ bin/fge api <Mod>` の自動付け）

行ごとに最大 2 つ付けると、40 行で 80 個・2,000 字ほど増え、guide の `MaxChars` と `clip` の割り振りも複雑になる（計画も本文を削る側の手当てを書いている）。
→ **行には付けず、出力の最後に 1 行でまとめる**方を勧める: `[module] 型・引数: bin/fge api UiDialog・UiTypewriter・TextDraw（上の表のファイルは開かない）`（出てきた順に重なりなく最大 5）。字数は 1 行に収まり、`clip` に触らず、`make module` の行の形も変わらない。footer と hint を 1 つにできる。
行ごとの方が効く根拠（記録で、担当が行末の案内を拾ったか）が無いなら、まとめ 1 行から始め、測りで足りなければ行へ広げる。
`（実例: …）` を見ない・既に `bin/fge api` がある時は付けない、のテストはまとめ 1 行でもそのまま使える。

## 5. テストと測り

- 足すテスト: 2-1（root がゲームで cwd が engine）・2-2（api-first → 同じ sed の 2 回目が通る）・2-3（300 行を超える engine の .flix で二重に止めない）・2-4（字数の上限）・`Draw.flix` の取り違え。
- 測り 3（止めた後に同じ読みを流した率）は良い。旧の記録でも数え直せるよう、「直読み」の数え方（Grep の path・Read・Bash の各道具）を `bin/fge` か小さなスクリプトに固め、旧 2 本にも流して旧の数字を同じ物差しでそろえると、スパイク 1 本の差でも判定できる。
- 1 本のスパイクではばらつきが大きいので、同じお題を 2 本流すと書く。

## 6. 決まりへの照らし

- `agents-pack/AGENTS.core.md` に書き足さない・engine の .flix を触らない: 守れている（go・lint-rules・settings・guide の文だけ）。
- 名前: `apiFirst`・`apiHint`・`DigestMods`・`modSection`・`maxDenies` は通じる。比喩の造語は無い。

## 80 点へ届かせるには

2-1（root で判定）・2-2（止める道を 1 回にまとめる）・2-3（read guard を今決める）・2-4（字数の上限）を計画に入れ、原因 C の sed の記述を直す。ここまでで 85 前後。案 2 をまとめ 1 行に変えれば 90 近く。
