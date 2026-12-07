# 直す往復の計画（調べ担当・読むだけ。実装は人の承認の後）

## 1. 結論（先に）
- 「直す = S1 の 44〜66%」は **数え方の見かけ**。breakdown の「直す」は直前の check が NG の間の書き込み全部で、NG のまま新規モジュールを書く手が入っている。
  新規書きと局所の直しを分けると、本当の直し（sed・python 置換・Edit）は **e1 1.7 分(7.5%)・e2 3.5 分(17%)・d2 1.2 分(6%)**。手の数は 15・20・7（応答の 15%・24%・9%）。
- 赤の件数（最大 264）と直す手間は比例しない。parse error の根 1 つが他ファイルの宣言を読めなくして膨らむだけで、直しは 1 手 5〜10 秒。
- だから「直す往復を無くす」で縮むのは多くても 1〜3 分（S1 の 5〜15%）。効かせるなら根の種類を 2〜3 個に絞って先回りする。時間の本体は書く（出力 13〜16 万字）と調べる。

## 2. 赤の種類（3 本の check の出力から。全件ではなく要約から取れた分）
直しの分 = 局所の直しの手の秒を種類に割り当てた概算。e1/e2/d2 の順。

| 種類 | 根 | 最大の連鎖 | 直しの分 | 代表例（直し） |
|---|---|---|---|---|
| A `fge.Mod.name` の完全修飾（parse） | 14 ファイル（5/5/4） | 264・198・158 | 約 0.6/1.0/0.3 | `Option[fge.Grid.Cell]` → 頭に `use fge::{Grid}` と `Option[Grid.Cell]`。`fge.Yarn.nodeOf` → `Yarn.nodeOf` |
| B 予約語（parse） | 11（4/4/3） | 43・340・145 | 約 0.4/0.4/0.2 | `let from = …` → `origin`。Doc 生成の欄 `def`・`use`・`run` → guard・useItem・flee（1 語ずつ 3 回の check で見つけた） |
| C スターター由来の dev/・test/ の赤（World・Pad・Doc の形が変わった結果） | 約 8 ファイル/本 | 108→179 が居座る | 約 3/3.7/1（書き直しを含む） | `Pending[Data]` が Unit・`Missing label 'cancel'`・`World.begin` が無い → Shots・Starts・E2e・Test* を書き直す。TestHero は 3 本とも git rm |
| D 標準・engine の名前と形の取り違え | 約 16 | 2〜7 | 約 0.4/0.7/0.3 | `Int32.clamp` が pub でない(5 回) → `Int32.max(0, Int32.min(..))`。`Option.isSome`・`Option.orElse`・`Map.fromList` が無い。組の順 `(arg, i)`→`(i, arg)`(3 回)。`Flow.Probe` → `Flow.ProbeRow`(2 本)。Rng の欄 `dist`(2 本) |
| E 構文・型の癖 | 約 7 | 49 | 約 0.2/0.5/0.2 | `case A \| B =>`(d2)・`{ x \| at = .. }` を `:::` の後に(e2)・`let list = (k, f) -> ..` は 1 つの型にしかならず 49 件(d2 → def に切り出し)・`hero :: List.append(..)` の括弧 |

- 取れた範囲: check の出力が取れたのは e1 17・e2 14・d2 6 回。根の数は直しの手から数えたので ±2 の幅がある。
- 道具の出力の誤り: 位置読みの名指しが 3 件外れた（e1 Battle:84 を 'else'、d2 ViewBattle:14 と :54 を 'let'。本当は choose・fge.X・`case A | B`）。担当は explain-error を余分に 1〜2 手引いた。
- 既にある tip が出ない例: e1 の 189〜221 件の check で `Undefined name 'Option.isSome'` の tip（explain-error.json）は処方箋の 5 本枠に押されて出ていない。

## 3. 担当は何を知らずに書いたか
- A: `fge` は package 名で、mod の名前は `use fge::{Grid}` で入れて `Grid.Cell` と書く。api・見本・エラー文のどこにも `fge.Grid.Cell` の形は出ないのに 3 本とも書いた＝Java の import の癖。parse error の行は「Expected ',' before '.'」で `fge.` に触れず、根のファイルを直すと次のファイルの根が出る（e1 は 4 回の check で 1 ファイルずつ）。→ 編集直後と根の残りの一括が先回りになる。
- B: flix-reserved.json はあるが、書く前に引く口が無い。Doc 生成の python は編集 hook の外。→ 編集直後の hook と「同じ語が他にもある」の一括。
- C: スターターの World を丸ごと差し替えるので、それを使う Shots・Starts・E2e・Test* が必ず赤になる。担当は新しい World・View を書き終えるまで放置し（正しい）、後でまとめて書き直す。ここは書く仕事で、先回りで消えるのは「何を直すかの探索」だけ。
- D: Flix の標準に無い名前は tip の表が既に 7 本あるが、出し方（5 本枠・行ごとに付かない）で届いていない。engine の形（Rng の `dist`・Flow の `ProbeRow`）は api-digest にある。

## 4. 打ち手（効く順）
**1. `fge.Mod.name`・予約語を編集直後に 1 行で返す（hook-flix-edit）** — go の道具の変更（承認が要る）。
- 消える根: A 14 + B のうち .flix 内の 7 ＝ 約 20 根（3 本で）。1 本あたり 0.5〜1.5 分（S1 の 3〜6%）と、連鎖 108〜264 件の赤。
- 触る所: `go/internal/hooks/` の flixedit（Write・Edit の .flix の中身を見る）・`bin/lint-rules/flix-reserved.json`。正規表現は `\bfge\.[A-Z]\w*\.` と check-fix-hints §4 の「名前の位置」だけ。出すのは additionalContext の 1 行（止めない）。
- 規模: M（go と test）。check-fix-hints §7 の「次の版の最初の候補」の実装で、重なりは §7 の 1 文だけ。
- 測り: 決定的に 2 つ。① engine と templates の正しい .flix の全行に当てて誤報 0（`fge.` を含む行が正しく有るか先に数える）。② 今回の 3 本の記録の Write・Edit の中身を再生して、A・B の根 25 件が何件当たるか（目標 8 割）。実走は S1 を 2 本（根の件数と、check 後の局所の直しの手の数）。

**2. 根の誤りの「残り」を全ファイルで 1 回数える（check の出力に 1 行）** — go の道具の変更（承認が要る）。
- 消える見込み: 1 つずつ見つかる連載（e1 の fge. 4 回・e2 の def→use→run 3 回）。check 回と応答が各 2〜3 減る＝約 0.3〜0.5 分/本。①を逃した所（Doc 生成の python が書いた RpgDoc・生成物）の保険。
- 触る所: `go/internal/explainerror/` の Report に「同じ誤りが他にもある: `fge.` ×n（View.flix ほか 3 ファイル）」。根の行から語を決め、src・test を字面で数えるだけ（java 不要）。
- 同時に誤名指し 3 件の直し（テストへ今回の 3 件を足す）。check-fix-hints の §4 の読みの補正で、重ならない（あちらは「根の語を名指す」、こちらは「その語の残りを数える」）。
- 規模: S〜M。測り: 3 本の check の出力を再生して、残りの数が実際の直しの手の対象と一致するか。

**3. スターター由来の赤を「今は直さない」と言い、直す所の一覧を出す（game-starter・game-starter-3d だけ）** — engine の .flix は触らない。
- 消える見込み: C の探索（Shots・Starts・E2e・Test* の何がどれに依存するか見に行く手）。書き直しそのものは残る。約 0.5〜1 分/本。
- 触る所: ① check の出力に「スターターのまま未変更のファイル n 本が赤（World の形を変えた結果）: Shots・Starts・…。World・View が固まってから 1 回で書き直す」を 1 行（git の差分で未変更を判定）。② テンプレ側で `test/TestHero` を持たない・Shots/Starts/E2e が World の組み立て 1 関数にだけ依存する形へ（3 本とも TestHero を消し、同じ 3 本を書き直した）。
- 規模: M（テンプレ 2 つと go 1 行）。測り: スターター差し替え後の S1 の C 区間の分（e1 3・e2 3.7・d2 1 が基準）。①だけ先に入れて効きを見る。

**4. 標準・engine の取り違えの tip を行ごとに出し、足す（explain-error.json）** — .flix は触らない。
- 消える根: D の約 16 のうち tip で言い当てられる約 10（isSome・orElse・fromList・組の順・`Flow.Probe`→`ProbeRow`・Rng `dist`）。約 0.4〜0.7 分/本。
- 触る所: `bin/lint-rules/explain-error.json` に tip を足し、キーが完全一致の物は処方箋の 5 本枠に入れず該当の行へ `→` で付ける。
- 規模: S。測り: 既存の explainerror のテストに今回の 10 件を足す（決定的）。
- 要相談の別案（engine の .flix を変える）: 取り違えが 2 本で重なった `Flow.Probe`（旧名の別名を残す）と Rng の欄名は、直す側ではなく engine 側の名前を寄せる案もある。engine 拡張の相談が要る。今回は tip の側だけ推す。

## 5. 先に入れる順と測り方の前提
- ①→②→④→③。①と④は決定的なテストで先に当たりを見られる。
- S1 の測りは「直す」を **新規書き / 局所の直し / 赤の調査** に分けて比べる（今の breakdown は混ぜる）。次のスパイクの目標は「局所の直しの手 15〜20 → 8 以下」「根の連載 4 回 → 1 回」。S1 全体の分の差は n=2 の揺れ（約 1.5 分）に埋もれるので、合否に使わない。
- 合計の見込み: ①〜④で 1 本あたり 1.5〜3 分。S1（19〜23 分）の 1 割前後で、残りの 8〜9 割は書く（出力 13〜16 万字）・調べる。直す往復だけでは「3 割縮む」は届かない。
- 既存の計画との分け方: check-fix-hints（出力の絞り・根・予約語の名指し・近い名前、merged）＝check を打った後の見せ方。check-watch（打つ回数・使い回し、merged）＝いつ打つか。本計画＝編集の直後（①）・根の残り（②）・スターター由来（③）・tip の出し方（④）。AGENTS.core.md には足さない。
