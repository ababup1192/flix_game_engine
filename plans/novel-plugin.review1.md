# novel-plugin 第 2 版のレビュー（1 回目・2026-12-08・opus）

対象: plans/novel-plugin.md（第 2 版）・plans/novel-plugin.notes.md。読むだけ（java・go・make・flix は流していない）。
`.flix` は `bin/fge refactor search|show|outline --cached` で引いた（engine 直下 約 25 回・テンプレート 約 10 回）。`.flix` に grep は使っていない（go の `internal/plugins/*.go` だけ grep した）。

## 点数: 68 / 100

人の方針（汎用で軽い・見た目のコードを持たない・Doc と連携・ノベルを作って遜色ないかを確かめる）への向きは合っている。
「ノベル以外の例 2 つ以上・100〜600 行」の線、ゲーム側に残す物の選び（Gate・Layout・タイトル）、見本 ① を先に作る順、§4.4 の控えは良い。
減点の主な所は 3 つ。(a) **engine に既にある部品との重複を見落としている**（`UiTypewriter`・`UiDialog`・`Transition`・`CameraRig` の揺れ・`UiFocusNav`・`UiDoc.rectsOf` ほか）。(b) 「見た目を持たない」と言いながら**矩形（＝レイアウト）を Plugin が計算する**形で、見た目の決めが Plugin に残る。Doc 連携は DocSpec の値だけで、`UiDoc` の道を比べていない。(c) Plugin をまたぐ契約（ロールバック・ロードの当て直し、入力の取り合い）が無く、ここが S6 で一番崩れやすい。

---

## 必須の指摘

### 必須 1. engine に既にある部品との重複を洗い直し、各 Plugin の「持つ物」から引く

計画 §1.1・notes は「`Typewriter`・`PropertyTween` 相当は engine に無い」と書くが、実際には engine_world に次がある（`refactor outline`/`show` で確かめた）。

| Plugin の持つ物（計画） | engine に既にある物 |
|---|---|
| dialogue-flow の字送り・速さ・全部出す | `UiTypewriter`（`Reveal`・`step`・`skip`・`visibleCount`）。旧の `Page` もこれを使っている。`UiDialog`（`Line`・`openWith`・`step`・`advance`・`visibleBody`・`apply`） |
| dialogue-flow の選択肢のカーソル（選べない項目を飛ばす） | `UiWidget.selectionMoveSkipping`・`UiMenu.moveCursor`・`clampIndex`・`scrollOffset` |
| dialogue-flow の行の割り（折り返し） | `RichText.wrapLinesBy`・`rubyLineCountBy`（字幅は `Char -> Float64`） |
| dialogue-flow のコマンド表の受け口（約 120 行） | `YarnCommands.Spec`・`spec`・`parse`・`toJson`（`vocab.json`・`bin/fge yarn` の検査と同じ表） |
| backlog のスクロール・つまみ | `UiScroll`（`visibleRows`・`stepRow`・`moreAbovePx`） |
| backlog のロールバックの元 | `YarnRunner.Bookmark`・`bookmarkOf`・`resume`、`Timeline.PlaybackLog` |
| stage-fx の tween の芯 | `Curve.ease`・`Curve.Ease`・`EcsTween`（tween は既に 2 つある。3 つ目を作らない） |
| stage-fx の背景の入れ替え・覆い | `Transition`（`Kind`・`Cover`・`Progress`・`start`・`advance`・`tOf`） |
| stage-fx の揺れ・寄り | `CameraRig.ShakeSpec`・`addTrauma`・`tick`・`shakeOffset`・`centerOn`（zoom） |
| system-menu・save-slots の当たり | `UiFocusNav.Target[k] = { key, rect }`・`update`・`hitTest`・`rectOf` |
| system-menu の音量 | `AudioMixer`・`AudioFade` |
| 全部の「描く側と当たりを同じ宣言から引く」（§1.6 決まり 1） | `UiDoc.rectsOf`（doc に「座標をコードにもう一度書くと二重管理になる」と同じ目的が書いてある） |

直す事: §1.1 に「engine にある物」の列を足し、上の表を写す。各 Plugin の行数を引き直す（stage-fx は Transition・CameraRig・Curve を使うと 450 行は大きすぎる見込み。残るのは旧の `PropertyTween`（`Clock.Time` で鍵ごとに積む表）と背景 2 枚の鍵の入れ替えだけかもしれない）。
旧の `PropertyTween` は `EcsTween` と役が重なる。Plugin へ写すのか、`EcsTween` で足りるのかを S0 で決める（engine 側を直すなら相談へ）。notes の「Typewriter・PropertyTween 相当は engine に無い」は誤りなので消す。

### 必須 2. 矩形（レイアウト）は Plugin が計算せず、ゲームから受け取る形にする。Doc 連携として `UiDoc` の道を S0 で比べる

§1.6 は「Plugin が `slotRectsOf(layout, state)` で矩形を返し、描く側も当たりもそれを読む」としている。でも、どこに何を何 px で置くかは見た目の決めそのもので、人の方針「Plugin に見た目のコードを入れない」の中心にある。これだと Plugin の口に `layout` の record（余白・行の高さ・列の数…）が増え続け、ゲームごとに違う置き方（縦横・小画面。旧の `Layout` 563 行・`Rail`）が Plugin へ漏れる。

直す形（おすすめ）:
- Plugin は**項目の論理の一覧**だけを返す（選択肢 i・履歴の行 i・設定の項目の鍵・セーブ枠 n と、選べるか・選んでいるか・値）。
- 当たりは、ゲームが渡す `List[UiFocusNav.Target[k]]`（または `k -> Option[Rect2]`）を Plugin の `interact` が受けて `UiFocusNav.hitTest`/`update` で決める。矩形の出どころはゲーム（`UiDoc.rectsOf`・自前のレイアウトのどちらでもよい）。「同じ矩形を描く側と当たりが読む」はこれでも守れる。
- 折り返しも同じで、Plugin が字幅を測らず、旧の `Page.show` のように**入るかどうかの述語 `fits: List[Line] -> Bool`** を受ける（ルビの段も述語の中に閉じる）。`measure: String -> Float64` を口に出すと、ルビ・字の大きさ・字間が Plugin の引数に増える。字幅を受けるなら engine に合わせて `Char -> Float64`。

Doc 連携: 人は「見た目を組むための数値やデータを返す・Doc と連携する仕組み」と言っている。計画の Doc は DocSpec の値（速さ・件数）だけで、描くのは全部 RawDraw のコードになっている。engine には `UiDoc`（JSON のレイアウト → Flex → `render`・`rectsOf`）と `UiStore`・`UiDialog.apply`・`UiSlots.fill`・`UiMenu.applyHighlight`（データを名前の道へ流し込む）がある。
S0 で次の 2 案を 30 分ずつ試して比べる（決める前に別案もスパイク）。
- 案 X（計画どおり）: ゲームが RawDraw で描く。
- 案 Y: ゲームが窓・選択肢・履歴・設定・枠を `*.ui.json` で書き、Plugin のデータを `UiStore` の道へ流す 1 関数をゲームが持つ。

比べるのは見本 ① の描くコードの行数と、見た目を変える時に触る場所。案 Y が通れば §1.6 の「描くコード 480〜800 行」は大きく減る見込み（必須 6 にもつながる）。

### 必須 3. Plugin をまたぐ「当て直し（ロールバック・ロード）」の契約を決める

旧の `WorldRead.restore` は、Mark の entry の舞台と頁からブックマークを当て直し、通ったコマンドを `Commands.Replay.Silent`（音と合図を落とす）で全部の処理へ流してから、舞台・頁を Mark の値で置き換える。つまりロールバック（行 15）・ロード（行 16）は **dialogue-flow・portrait-cast・stage-fx の状態をまとめて巻き戻す**仕組みで、旧のテスト `testRollbackOverAChoiceUndoesItsVariables`・`testLoadingRestoresPlaceAndStage`・`testRollbackWorksOnLinesReplayedByALoad`・TestCast の `testAPartialSaveKeepsTheActorsTheReplayShowed` がそれを見ている。
計画は「Plugin どうしは互いの型を持ち合わない」「backlog は dialogue-flow だけに requires」としているが、それで backlog がどうやって立ち絵と背景を戻すのかが書かれていない。

直す事: §1.4 に次を決めて書く（S0 の試しにも入れる）。
- コマンドを受ける Plugin は全部、表の処理に `Live / Silent` の区分を受ける（音・合図・tween を飛ばして終わりの値へ置く）。
- 各 Plugin は自分の State の `toJson`・`fromJson`（または `snapshot`/`restore`）を差し出す。束ねる・戻すのはゲームの World。
- backlog と save-slots は「戻す」をゲームから関数（`restoreTo: (Bookmark, w) -> w` のような形）で受け、他の Plugin の型を知らない。

§8 に「当て直しの契約」を 1 行足す。

### 必須 4. 入力の取り合い（どの Plugin が先に食うか）を決める

`dialogue-flow`・`backlog`・`system-menu`（確認の窓）・`save-slots` がそれぞれ `interact` を持つ。けれど、確認の窓が開いている間は他を止める（行 17・`testAskingStopsTheStoryClockAndBlocksAdvance`）、履歴を開いている間は台詞を送らない、の順をどこで決めるかが「system-menu が順の関数を持つ」だけになっている。system-menu は他の Plugin を知らないので、それだけでは決まらない。
また §1.3 の「Plugin が `Resources.system`・`Resources.view` へ渡す」は形が合わない。`App.game` が受ける update と view は 1 つずつで、game-starter の `Game.app` は `Resources.system(Controls.update)` の 1 つしか渡していない。繋ぎは `Game.flix` ではなく、ゲームの `Controls.update` と `View.frame` の中に入る。

直す事: 共通の形を 1 つ決める。例: 各 `interact` は `(State, Consumed)` を返し、ゲームが上の層から順に呼んで、食われたら止める。手本の Controls にその並びを書く。§1.3 の「配線 40 行」は Controls と View の中で数え直す。`paceOf`（時計を止める）も同じ表に入れる。

### 必須 5. 「同等」の線の穴を埋める（場面の抜け・test の中身・flow の不変）

- **場面の抜け**: §4.1 の「主な場面」に `eaves`・`studio`・`invite`・`still` が無い。stage-fx の受け持ち（行 4・10）が指す場面はまさに `eaves`・`studio`・`invite`・`ending` なので、stage-fx の見た目は `ending` 1 枚でしか確かめられない。主な場面に `eaves`・`studio`・`invite` を足す。また「主な 12 場面」と書いて実際は 12＋5＝17 枚を並べている（§0・§4.1・§5 S6・§6 決め 4 で数がずれる）。数をそろえる。
- **差の画素 5% の目安が弱い**: 字が主の場面では、ルビ 1 つ・話し手の名前・選択肢 1 つが欠けても 1% に届かない。逆に写真の背景のぼかしが少し違うだけで 5% を超える。画素の割合は並べる順を決めるのに使い、合格の線には**要素の有無の比べ**を足す。例: 場面ごとに見える物（話し手・行の数・ルビの数・選択肢の数と選べるか・立ち絵の鍵・背景の鍵）を probe か `Tape.ScreenObject` で出し、旧の控えと字で比べる。§4.4 の控えにこの一覧も入れる。
- **test の中身**: 「行ごとに 1 つ以上の test が緑」では、新しく書いた弱い test でも通ってしまう。§4.2 の表に名前が出ている旧の test（約 50 本）は**同じ意味の主張のまま全部写す**ことを求める線にする。残りの約 580 本は、行ごとに「写す・捨てる（理由）」の一覧を S8 で出す。
- **flow の不変**: e2e は「`.flow` の 7 本と `vocab.json` を旧とバイト一致のまま使う（直すのは見本の `E2e` の中身だけ）」と明記する。flow の役・probe を見本が決め直せると、`expect` を合わせに行けてしまう。コマンドの表を複数の Plugin に分けるなら、`vocab.json`（`Talk.vocab` の生成）が合わさって旧と同じ動詞・役になることも §4.1 の語彙の行に足す。

### 必須 6. 「軽いけど価値がある」を測る数を決める

人の確かめは「プラグインで実際にノベルを作り、遜色なく作れるか」で、出来た物の同等だけでなく**作る手間**も問うている。計画の見込みでは、見本 ② のゲーム側が 7,000〜8,000 行（旧 12,845 行の 55〜60%）。描くコード 約 2,100 行は旧から写すだけで、Plugin が減らすのは約 2 割になる。これで「価値がある」と言えるかを判断する数が計画に無い。
直す事: §4.1 に「価値」の行を足し、例えば次を出す。
- 見本 ① のゲーム側の行数。目安として、Plugin なしで同じ物を書いた見込みの半分以下。
- 見本 ② のゲーム側の行数と、そのうち旧から写しただけの行の割合。
- 新しい会話を 1 つ足す時に触るファイルの数。

数値の目安は §6 の決めに足して人に返す。必須 2 の案 Y の結果もここで効く。

### 必須 7. 見積と行数の食い違いを直し、S0 を割る

- 行数: §0 は「合計約 2,000〜2,500 行」、§1.2 の表を足すと 550＋250＋450＋450＋450＋400＋200 ＝ **2,750 行**（notes も 2,750）。
- 時間: §0 は「約 50〜60 h（幅 45〜70）」、§5 は「計 64〜72 h」、その直後に「レビュー込みで約 60〜75 h」（レビューを足したのに下限が下がる）。数を 1 つにそろえる（必須 1 で行数が減るので、引き直した後の数で）。
- S0 の 5 h に入れすぎている。旧の基準を撮る（35 場面の描き出し・flow 7 本・tape、java・make は 1 人ずつ）、試しの Plugin、T1・T2 の読み、関数名の確定、3 つの API 案、それに必須 2・3・4 の試しが入る。**S0a 控え（旧を移す前に必ず終わらせる・2〜3 h）**と **S0b 試し（3〜5 h）**に割る。
- S0b の試しは見本 ① の形（話しかける → 選択肢）だけでなく、**ノベル側で一番崩れやすい所**（`NovelBeat` の待ち 3 種＋ロールバックの当て直し＋Silent の当て直し）を API 案の上で 1 本通す。RPG の見本で先に口を固めると、S6 で NVL の頁・待ち・当て直しが合わずに作り直しになりやすい。
- S6 の 12〜15 h は少ない見込み。`WorldRead` 816 行などの規則を新しい口の上で書き直し、7,000 行を組み、e2e 7 本を通す段なので、S0b の後に実測で直す前提を §5 に明記する（§6 決め 8 と同じ）。

### 必須 8. T1 の assets は「無ければ置く・あれば触らない」にする。T2 の今の形を読み直す

- T1: Plugin が写す Doc の既定 json は**ゲームが値を直す物**（README の「値はゲームの Doc から引数で渡す」）。src と同じ「元と違えば止まる」にすると、値を直した後の `plugin add`（requires の親を足す時を含む）が毎回止まる。assets は「無ければ置く・在れば比べず触らない」（種の json）と決め、`projectFields` の足し方も書く（同じ鍵が在る時に止めるか残すか・2 回流して何も変わらないか・配列 `editor.resources` は足すだけか）。
- T2: 今の `go/internal/plugins/add.go` の `collect` は既に `src/Plugin/**` を辿り、`checkDuplicateMods` で mod 名の重なりを止めている。`plugins.go` の `checkLayout` が止めるのは `src/` 直下の `Plugin.flix` 以外だけ。計画の「今の copy は `src/Plugin/<Name>.flix` の 1 本を想定」は半分誤り（1 本を想定しているのは「次」の案内に出す `mainMod` だけ）。T2 の残りは見た目の語の検査と `mainMod` の案内だけになる見込みで、見積を引き直す。
- 見た目の語の検査は字の部分一致にしない（`Scene` は `SceneName` のような語やコメントにも当たる）。`RawDraw.`・`Scene.`・`Scene3d.`・`Sprite.`・`PxSprite`・`Render.`・`SortingLayer.`・`ZBand.` の mod 修飾と `use` の行で見る。必須 2 で案 Y を採るなら、`UiStore` を許すかも決める。

---

## 任意の指摘

1. **名前**: `stage-fx` の `stage` は業界ではステージ（面・レベル）の意味が先に来て、ノベルの「舞台」と読まれにくい。中身が背景の入れ替えと画面の演出なら `screen-transition`（Unity・Godot の「scene transition」に近い）か `screen-fx` の方が通る。`system-menu` は VN の言い方で、一般のゲームなら `settings-menu`（中身が設定＋確認なら `options-menu`）の方が伝わる。`dialogue-flow` は engine の `Flow`（e2e の flow）と語が重なる。`dialogue-pacing` か `dialogue-presenter` も候補にする。`portrait-cast` は良い。
2. **system-menu に確認の窓を入れる束ね方**: save-slots が確認の窓のためだけに system-menu を requires するので、RPG でセーブ画面だけ欲しい時も設定画面が付いてくる。確認の窓は `UiDialog` か小さい `Pending` の状態で各 Plugin に持たせるか、save-slots が「確認してよいか」をゲームから関数で受ける形にすると、requires が `save` だけになる。（必須にはしないが、計画 §6 決め 1 の代替案と合わせて人に見せる価値がある）
3. **dialogue-flow の中のノベル寄りの物**: NVL の頁の積み方（`Page.NextLine`・`ThemeDoc.WindowKind`）と `NovelBeat` の待ち 3 種（`WaitOrTap`・`LineWait`・`SwitchWait`）は、RPG の会話ではほぼ使わない。dialogue-flow の中でも「積み方」を引数（1 行ずつ・頁に積む）にして既定を 1 行ずつにし、待ちは `YarnRunner.waitUntilOf` の上に薄く乗せる。見本 ① で使わない口が 3 割を超えたら分ける合図にする。
4. **dialogue-tape の 2 つ目の使い手**: 「RPG の会話のテスト動画・チュートリアルの録画」は同じ使い方の言い換えに近い。engine の `Tape` の S2（`writeTape`）が無い間は計画から外し、S7 を「S2 の後に別計画」としてもよい（7 つ → 6 つ。§6 決め 1 の行が軽くなる）。
5. **手本を agents-pack に置く案**: 写して直す手本は、templates を外した理由（写しが engine の変化に追いつかない）を小さく繰り返す。置くなら見本 ① を bench の門で毎回 check し、手本はそこから生成する（手で写さない）と書く。
6. **Clock の型引数**: 旧の `PropertyTween`・`YarnRunner` は `Clock.Time[c]` の型引数 `c` を持つ。Plugin の State が `State[c]` になると、ゲームの World の型と row の受け方（§1.4）に `c` が入る。S0b の試しで `c` を持ったまま row で繋げるかを 1 行見る。
7. **§2 の engine の口の一覧**に `UiTypewriter`・`UiFocusNav`・`UiScroll`・`Transition`・`CameraRig`・`Curve`・`YarnCommands`・`UiDoc` を足す（必須 1 の結果）。
8. **見本 ② の assets 6.5 MB**: 主な場面の写真を縮めた版を別に作り、bench の門はそれで回す案も §6 決め 2 の代替に書く（engine リポの重さと、写真の画素差の扱いを分けられる）。
9. **e2e の `tape*.flow` 3 本は S7（dialogue-tape）に依存する**。S7 を後に回すなら、§4.1 の「e2e 7 本」は「S7 が済むまでは 4 本」と段ごとに書き分ける。
10. **§4.2 の行 2（ルビ）・行 6（字の置き場）**は、ゲーム側＋engine の `RichText` が受け持つ。必須 2 の述語 `fits` の形にしたら、その述語の test（ルビで行が増える・小画面で頁が送られる）を見本に置くと書く。
