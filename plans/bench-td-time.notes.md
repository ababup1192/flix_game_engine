# お題 C（3D タワーディフェンス）時間の内訳 引き継ぎメモ

測り方: 各 transcript の `api-request`（送信時刻）→ assistant 各ブロックの最後（生成）→ tool_result（道具の待ち）を応答（message.id）ごとに集計。
道具は scratchpad の `an.py`（読み込み）・`phase.py`（段の割り当て）・`ctx.py`（文脈）。thinking の本文は空（署名のみ）なので、
考えた分と書いた分は出力トークンの合計でしか分けられない。出力トークンは文脈に残る（delta ≈ out で確認）。

## 段 1: 3 エンジンの時間の割り振り

| | 合計 | 生成 | 道具待ち | 応答 | 出力 tok | tok/秒 | 最大文脈 | cache 読み |
|---|---|---|---|---|---|---|---|---|
| flix | 1677 秒（28.0 分） | 1233 秒（74%） | 439 秒（26%） | 111 | 147.9k | 120 | 380k | 30.8M |
| Godot | 1194 秒（19.9 分） | 830 秒 | 166 秒 | 45 | 98.9k | 119 | 215k | 8.0M |
| Unity | 1060 秒（17.7 分） | 828 秒 | 225 秒 | 43 | 100.6k | 122 | 217k | 6.7M |

**Godot・Unity は先頭に無駄がある**（flix は無い）。Godot は 15:48:19→15:51:36 の 197 秒、人の割り込み（`/autocompact 1000000`）で何も進んでいない。
Unity は最初の生成（17k tok・173 秒）が「却下」されて捨てられ、割り込み後にやり直した（先頭 190 秒）。
これを除いた正味: **Godot 997 秒（16.6 分）・Unity 870 秒（14.5 分）**。flix との差は 20.0/17.7 分の比較より大きい（+11.4 分・+13.5 分）。

生成の速さは 3 者とも約 120 tok/秒。つまり**生成の時間 ≈ 出力トークン数**。flix の生成が長いのは出力が +49k tok 多いから（+410 秒）。
道具待ちは flix 439 秒の内訳: 120 秒上限の詰まり 123・make render 5 回 62・make test 11 回 61・git commit（pre-commit）9 回 51・
make run/flow 41・fge check 明示 11 回 35・lint 3 回 24・Write 後の hook の check 23（1 回 1〜4 秒）・doc-schema 13。**check の待ちは全部で約 1 分（3.5%）で、時間の主因ではない**。

## 120 秒の詰まり（3 者とも 1 回ずつ。環境の罠）
- flix 73 手目: `rm test/TestDbg.flix && ... make render` が止まった。出力は `remove test/TestDbg.flix?` で、シェルに `alias rm='rm -i'` があり、
  確認の入力待ちのまま Bash の 120 秒上限でバックグラウンドへ回った（その後 TaskStop）。123 秒 + 後始末の 3 応答。
- Godot 35 手目も同じ（出力の末尾が `remove tests/_boss_tmp.g`・120 秒）。Unity の 120 秒は package の取り込み（別の理由）。
- 直し方: ベンチの環境で `rm` の alias を外す、または依頼文・AGENTS に「消すのは `rm -f`」と書く。

## 段 2: flix の段ごと（応答数・秒・出力 tok）と、同じ段の Godot・Unity

| 段 | flix | Godot（正味） | Unity（正味） |
|---|---|---|---|
| 下調べ（読む） | 12 応答・70 秒 | 2・8 | 0（先頭の無駄の中） |
| 設計の思考（道具なし） | 3 応答・211 秒・21.7k tok | 1・285 秒・29.0k | – |
| 環境（project・package） | – | – | 8・161 秒（うち取り込み 120） |
| 初稿を書く | 18 応答・554 秒・73.0k | 6・276・39.2k | 8・392・52.3k |
| コンパイルの赤を直す | 13 応答・103 秒・9.9k | 3・14・1.3k | 2・10・1.1k |
| 設定・素材（project.json・音・doc-schema・glyph） | 10 応答・114 秒・7.7k | 0（初稿に含む） | 0（初稿に含む） |
| テストを書く・直す | 9 応答・121 秒・8.9k | 2・43・5.7k | 2・58＋回して直す 98 |
| 実行・絵・デバッグ | 17 応答・260 秒（うち詰まり 123） | 13・95 | 8・91 |
| バランス bot・調整 | （テストに含む） | 13・216（うち詰まり 120） | – |
| 文書（DONE/NOTES） | 3 応答・41 秒 | 5・60 | 3・54 |
| lint・コミットの門 + 最終 test + 報告 | 26 応答・200 秒・10.5k | 0 | 0 |
| 先頭の無駄 | 0 | 割り込み 197（除外済み） | 190（除外済み） |
| 計 | 1677 | 997（+197） | 870（+190） |

flix の正味差（対 Godot +680 秒）の中身: 初稿 +278・門 +200・設定素材 +114・赤 +89・テスト+実行+bot の合計 +27・文書 −19・下調べ+設計 −12。
**flix にしか無い 4 つ（初稿の量・門・設定素材・赤）で約 11 分**。下調べ・設計・文書は同じ。

### check の赤（hook の NG が 11 回・OK に戻ったのが 3 回）
種類（根の数。1 回の赤に複数入る）:
- 予約語を名前に使った: **3**（`from`（Board:105）・`case`（Battle:146、同じ原因で NG が 2 回続いた）・`run`（World:86）。Models:54 の Parse Error も連鎖）
- 無い・使えない標準名: **5**（`Either`/`Right`・`Float64.compare`・`Int64.fromInt32`・`Int32.clamp` は pub でない・`Left`→`Still` の一括置換で壊した `List.foldStill`/`String.dropStill`/`takeStill` は自作の誤り）
- 雛形のモジュールを `git rm` した後の参照の残り: **1 回で 80〜447 件**（KeysDoc・WalkDoc・Hero・OrbitCamera・World.Input。Controls/SceneView/Game）
- 型の取り違え: **3**（E6217 checked_ecast 不要・`()` と record が合わない・StackData の欄 `post` の過不足）
- 使われていない def（Redundancy）: **1 回 5 件**（lint 側の pub-no-caller と同根）
赤の往復に使った時間は合計 103 秒（1.7 分）。**赤は主因ではない**。1 回の赤は 15〜30 秒で直っている。

### 門（commit 前の検査）が止めた理由（commit を試した 9 回・--no-verify の amend は auto mode が拒否）
lint-flixlint の `test-calc`（テストの中で List.foldLeft）・pub-no-caller（20 件超）・doc-refs（doc に呼び手を書いた）・
value-discard（`let _ = b`）・list-sort-quadratic（3 か所）・quadratic（foldLeft の中で exists）・view-perf（毎コマ Mesh3d.fromPolygons）・
最後に test の期待ずれ（雷の跳ぶ先）。**check では出ず、commit で初めて出る検査が 7 種**。お題は commit を求めていない（AGENTS.md にも必須の記述は無い）が、flix の担当は自分で commit した。

## 段 3: 一番大きい本文

| | 本文 | 文字数 | 出力 tok | 秒 | tok/文字 |
|---|---|---|---|---|---|
| flix | Battle.flix（1 回の Write） | 24.1k | 15,091 | 113 | 0.63 |
| flix 2 位以下 | View.flix 18.4k・9,591 tok・65 秒 / Models 11.9k・6,791・47 / World 9.9k・6,761・51 / Stats 10.9k・5,623・39 | | | | |
| Godot | stage.gd | 30.8k | 16,430 | 113 | 0.53 |
| Unity | GameMain.cs | 53.4k | 23,870 | 166 | 0.45 |

どの 1 本も同じ ~120 tok/秒。1 本の大きさは flix が最大ではない。**効くのは本数と合計量**: 書いた合計は flix 約 162k 字（Write 108k + heredoc/python 58k）・3.1k 行、
Godot 94k 字・3.1k 行、Unity 125k 字・2.9k 行。**行数は同じで 1 行が長い**（flix 52 字/行・Godot 30・Unity 43）。型注釈・効果の注釈・Option の match の分。
コメント行は flix 240 行（8%）で Godot 87・Unity 98 の約 2.5 倍（WhyNot）。非 ASCII は 4%（コメント分で約 4〜5k tok ≈ 40 秒）。
初稿の段の出力は flix 73.0k tok（554 秒）・Godot 39.2k（276）・Unity 52.3k（392）。

## 段 4: 文脈（flix 380k、Godot/Unity 215〜217k。差 +164k）

| 内訳 | flix | Godot | Unity | 差（対 Godot） |
|---|---|---|---|---|
| 最初の文脈 | 83.3k | 77.8k | 76.8k | +5.5k |
| 自分の出力（thinking + 本文。残る） | 147.9k | 98.9k | 100.6k | **+49k** |
| 道具の戻り + hook 文（出力以外の増え） | 149.4k | 39.4k | 40.0k | **+110k** |
| （うち起動時の共通分） | 14.8k | 14.4k | 14.4k | 0 |

差の主因は **道具の戻りと hook 文の +110k**（出力の +49k より大きい）。上位（出力を除いた増えの大きい順）:
1. 雛形の src 全部を 1 回の cat で出し、保存されたファイルを Read（2〜3 手目）: 20.9k
2. ToolSearch `computer-use`（66 手目。画面を見ようとして道具の定義を全部取った）: 18.1k。直後の app_zoom は意味のない呼び出し
3. Doc 系 4 ファイルと game.json と Shots を cat（8 手目）: 9.3k
4. `fge guide 3d`・`time-audio`・`input-platform` を 3 本（5 手目）: 8.1k
5. LookDoc・WalkDoc・look.json を cat（13 手目）: 5.7k
6. `art/sound.snd.star` と `fge snd ops`（47 手目）: 4.1k
7. SPEC + ls（0 手目）: 3.6k（Godot/Unity は 6.7k 字で同じ程度）
8. `lint/rules.flix` を書き換える python（86 手目）: 3.3k（85 手目の sed -n 1,80p も 3k 弱）
9. `flix-docs` SKILL + api（14 手目）: 3.3k
10. 残り約 58k は約 100 回の小さな戻り（check の全文・test の末尾・pre-commit の出力）が 1 回 0.6k ずつ
Godot/Unity は最大でも 9.3k（Godot の skill 3 本の読み）で、あとは 3k 以下。画像の Read は 0.7〜2.5k で軽い。
書いた本文の大きさ（文字）: flix 175k・Godot 102k・Unity 136k（Write + Bash の heredoc/python + Edit の合計）。
応答 111 回 × 平均文脈 283k が cache 読み 30.8M の中身（Godot 45 × 181k、Unity 43 × 161k）。

## 段 5: 打ち手（効く分数は flix 28.0 分からの見込み）

1. **`rm` の alias で 120 秒詰まる罠を外す**: −2.2 分（123 秒 + 後始末 3 応答）。根拠は 73 手目の出力 `remove test/TestDbg.flix?` と `alias rm='rm -i'`。
   engine の拡張は不要（ベンチの環境か依頼文）。Godot も同じ罠を踏んでいるので、直せば 3 者とも短くなる（flix だけの差は縮まらない）。
2. **commit で初めて出る検査を、書く時の hook（`[check]`）と同じ画面で一括して出す**: −2.0 分（門 200 秒 → 60 秒）。
   根拠は 26 応答・commit 9 回・止めた理由 7 種（check では出ない）。pub-no-caller・list-sort-quadratic・value-discard・view-perf・test-calc・doc-refs を
   check が OK になった時の hook で先に出し、直す先（Sort.sortStableBy など）も 1 回で出す。**engine の拡張（hook の追加）なので相談が要る**。
3. **新しいファイルを丸ごと書く仕事を並列に配る**（雛形の AGENTS.local.md に既にある節。今回 Agent 呼び出しは 0 回）: −3〜4 分、
   かつ本文 73k tok が本体の文脈に入らなくなり最大文脈も約 −70k。根拠は初稿 18 応答・554 秒のうち、Stats/Board/Shapes/Models/World/View/SceneView は互いに独立して書ける。
   見込みの内訳: 書く時間の長い 3 ファイル（Battle 113・View 65・Models 47 秒）を別担当にすると本体の道筋が約 −225 秒、依頼文を書く分が +60 秒。
   engine の拡張は不要（依頼文の守り方・ベンチ条件の確認）。ただし「担当は 1 本」の条件に子の担当が許されるか確認が要る。.flix を書く担当は同時 1 人の決まり（型検査が相手の書きかけで止まる）があるので、並べられるのは「違うフォルダ・違う種類の仕事（絵・テスト）」までかもしれない。**この見込みは不確か**。
4. **初稿の量を減らす汎用の部品**: −1〜1.5 分（出力 −8〜10k tok）。盤（升の格子）・経路探索（BFS）・波の出現表・「道に沿って進む敵」は TD に限らず
   パズル・SRPG・ローグライクにも要る。flix は Board（3.6k tok）と Battle の経路・波（約 6k tok）を毎回書いた。**engine の拡張。汎用性（格子・経路・時刻つきの出現表）で相談**。
   行の長さ（52 字/行）は言語の性質で縮められない。
5. **設定・素材の定型を既定にする**: −1 分（114 秒）。`project.json` の title/designWidth・`glyphs: auto` を `used` に直す往復（render 15 秒 + sheet.png を 2 回 Read）・
   `fge task doc-schema`（13 秒）・`art/sound.snd.star` の書き換えは、雛形の既定か `make new-game` の引数で済む。**雛形の変更（game-starter-3d のみ）**。
6. **赤の予防（予約語と存在しない標準名の早見を最初の画面に）**: −0.7 分。予約語 3 件・存在しない名前 5 件・雛形モジュール削除後の参照 80〜447 件。
   `from`/`case`/`run` などの予約語表、`Either`→`Result`・`Int64.fromInt32`→`Int32.toInt64`・`Int32.clamp`→`Num.clampInt` の対応、
   「雛形のモジュールを消す時は `refactor usages` で残りを先に見る」を `fge guide` の 1 行目か、最初の Write の前に 1 回出す hook に。
7. （文脈のみ）**雛形全体の一括 cat と ToolSearch の寄り道を避ける**: 文脈 −39k（cache 読み約 −3.5M）。時間は −0.3 分ほど。
   `fge refactor outline` と `bin/fge guide` を最初の画面で案内している（既に表にある）のに、全文 cat が選ばれた。

合計の見込み: 2.2 + 2.0 + 3.0（3 は半分で見積もり）+ 1.2 + 1.0 + 0.7 ≈ 10 分 → 28 分 → 約 18 分。Godot の正味（16.6 分）・Unity（14.5 分）に近づく。
ただしお題どおり「テストを減らす・品質を落とす」は入れていない。1・2・5・6 は品質に触れない時間だけの削りで、3・4 は書く量を別の担当・部品へ移すだけ。

## 注意
- Godot/Unity の「却下された生成」「割り込み」は依頼側の操作で、flix には無い。報告の 20.0/17.7 分は先頭の無駄込みの値。
- thinking の本文は記録にない。「設計の思考」の段は道具を呼ばない応答（12・14 手目と Godot 2 手目）の出力トークンから出した。
- 段への割り当ては応答の番号で手で決めた（scratchpad の phase.py）。境目の応答（例: 設定素材の 46〜55）は他の段へ寄せる余地がある。
