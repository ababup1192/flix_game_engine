# docs-trim 引き継ぎメモ

計画と下調べは `plans/docs-trim.md`（main の作業ツリーにある。この枝には入っていない）。

## 段 1（engine-dev.md・AGENTS.core.md）— 済

枝 `docs-trim-s1`（worktree `/Users/abab/Desktop/fge-docs-trim`）。main へは入れていない。

### 削った量

| ファイル | 前 | 後 | 差 |
|---|---:|---:|---:|
| `docs/engine-dev.md` | 12,063 | 10,968 | −1,095 |
| `agents-pack/AGENTS.core.md` | 10,230 | 9,494 | −736 |
| 生成したゲームの `AGENTS.md`（game-starter・topics 既定） | 18,030 | 17,294 | −736 |

見積もり（2,600・1,500）より少ない。残りの大半は refactor の表・動詞の表・docs への導線・早見表の行で、
どれもコマンドの形か門（docs-links・core-bridge・core-skills）が見る字なので削らなかった。

### 何を削ったか

engine-dev.md:
- 会話ポリシーの「日本語で会話」（AGENTS.md の「どちらにも要る最小限」にあり、両方が CLAUDE.md で import される）。
- 言葉づかいの 3 項目を箇条にまとめ、例の列挙と「読み手はエンジニア」「1 つの字が 4 つの意味」を削った。
- 「AGENTS.md を読めと書くだけでは守られなかった」（由来）。
- 名前の付け方の前置き・Bevy の render-from-World の説明・「Flix 0.78」の版。
- レビュー役の 2 文を言い切りへ（「〜しましょう」→「見させる」）。
- 仕事の配り方の「試行錯誤の過程を…余地が減る」（理由の説明）。
- コメントの方針・絵と音・検証・スキルを持たないエージェントへ、の言い過ぎを 1〜2 行へ。
  「`flix check` で足りる」→「`flix check` だけ回す」と言い切りへ。
- 依頼文に必ず書く 3 つの 2 行（commit 6fd7893bb）は 1 字も変えていない。

AGENTS.core.md:
- 版上げの上書きの文を 1 文へ。
- 「早見表は核（下）と節に分かれている」（sync-agents が生成する「早見表の引き方」の節と重複）。
- `java -jar` の理由の「Maven の取り物の共有の置き場を通らず」。
- `bin/fge` でも打てる 13 語の列挙（「一覧は `bin/fge`」は残す）。
- 「この表（核）には毎回の最初の 10 分に要る行だけ…」の 2 行（生成される「早見表の引き方」と 26 行目に同じ事）。
- guide の行の 18 節の列挙（「節の一覧は `bin/fge guide`」へ。ゲームの AGENTS.md には節の目次が生成される）。

### 試しの後に足した言葉

- engine-dev.md「refactor が落ちたら grep へ戻らない」に「直せない時も grep・`sed -n` で代えず、止めて人へ言う」を足した。
  削った後の E3 で、テンプレートの索引が作れない時に担当が grep と `sed -n` へ戻った（削る前の E3 は別の原因で落ち、止まっていた）。
  足した後の E3 は止めて報告した。

### 58 の決まりの残り場所（この 2 本に関わる物）

番号は `plans/docs-trim.md` 3. の番号。「同」は前と同じ節に同じ意味で残した物。

| # | 決まり | 残した所 |
|---|---|---|
| 1 | 日本語で会話 | `AGENTS.md`「どちらにも要る最小限」（engine-dev の重複を消した）・ゲームは AGENTS.local.md／ゲームの AGENTS.md の頭（変更なし） |
| 2 | 業界の語・言い換えない・造語しない・比喩で名付けない | engine-dev「会話ポリシー」の 3 項目・core「判断の向き」2 項目目（同） |
| 3 | 名前を探す順・動詞の表・1 動詞 1 意味 | engine-dev「名前の付け方」1〜3（表はそのまま）・core 同 |
| 4 | 非 pub enum + `pub type alias`・直すついで・一度に替えない | engine-dev「名前の付け方」4・core「取り違えは型で止める」（同） |
| 5 | 大きな変更はレビュー役と 80〜90 点・実装後も見させる | engine-dev「設計・実装」（言い切りへ） |
| 6 | engine/ の拡張は実施前に相談・判断軸は汎用性 | engine-dev「設計・実装」（1 字も変えず） |
| 7 | 渡さない物（相談・リリース・コミット・緑の確かめ） | engine-dev「仕事の配り方」1 段落目 |
| 8 | 同じパッケージを 2 人に触らせない | engine-dev「仕事の配り方」（同） |
| 9 | サブエージェントが使えない時は止まっていると言う | 同 |
| 10 | 絵の担当に「画素の差が出たら入れる前に止めて報告」 | engine-dev「仕事の配り方」（同）・core 早見表「画素の差が出た時のコミット」 |
| 11 | 段・引き継ぎメモ・入口の名前・差の数を先に | engine-dev「依頼文に必ず書く 3 つ」と次の行（1 字も変えず） |
| 12 | .flix を任せる時は表を貼り、引いた回数と grep の理由を報告させる | engine-dev「.flix の名前を探す」3 つ目の箇条（由来の括弧だけ削った） |
| 13 | refactor が落ちても grep へ戻らずログ・devbox の jdk | engine-dev 同（「直せない時も止めて言う」を足した） |
| 14 | How / What / Why / WhyNot・由来と旧実装を書かない | engine-dev「コーディングポリシー」 |
| 15 | 5 性質・画風はゲームごと・テンプレどうしでそろえない | engine-dev「絵と音」（例外の書き方は drawing-floor） |
| 16 | visual-dict・/pixel-art を引いていなければ未着手 | engine-dev「スキル」（1 字も変えず） |
| 17 | 現状把握は `make status` から | engine-dev「検証」 |
| 18 | テストは絞る・全量はリリース直前の 1 回 | engine-dev「検証」（太字の文は同じ・「だけ回す」と言い切り） |
| 19 | 規約を直したら本文を直す | engine-dev「スキルを持たないエージェントへ」 |
| 20 | 文書を丸ごと読まず `bin/fge guide <語>`・見出し → offset/limit | core「文書の引き方」（太字を先頭へ） |
| 21 | engine にある物を自前で書かない・一番高い API を疑う | core「判断の向き」1 項目目（同） |
| 22 | データは Doc・文言は Doc | core 同 |
| 23 | テストはルール・進行・収支と橋渡し・期待値は Doc から | core 同 |
| 24 | 区切りごとに NOTES.md の先頭へ 3 行 | core 同（「3 行書く」と動詞を足した） |
| 25 | 絵の周回を指す・`--max N` | core 同 |
| 26 | サブエージェントには rules とスキルを名指し | core 同 |
| 27 | フックの無いエージェントの手順 | core 同（1 字も変えず） |
| 28 | 起動は自分で止める `make run RUN_SECONDS=40` | core 早見表（同） |
| 50 | 新しい仕組みは 1 行 + お題・足すのと対で消す | core「やりたいこと → 道具」前置き（改行だけ詰めた） |
| 54 | jargon（新しく書いた行） | engine-dev「会話ポリシー」（コマンドと WORDS の案内はそのまま） |
| 57 | 画素の差のあるコミット・`reference update` を同じコミットに | core 早見表（「無いと pre-commit が止める」へ縮め、仕組みの名前は残した） |
| 58 | 核 10 KB などの上限 | `bin/lint-rules/sync-agents.json`・Go のテスト（文書には元から無い） |

29〜49・51〜53・55・56 はこの 2 本に無い（drawing-floor・render-loop・performance・release などの側）。段 1 では触っていない。
**消した決まり・意味を変えた決まりは無い**（13 は足しただけ）。

### 試しのお題と結果

流し方: `claude -p --model opus --max-turns 8 --max-budget-usd 1.5`、Agent は使わせない。engine のお題は worktree、
ゲームのお題は game-starter を写して置き換えた使い捨てのゲーム（`ENGINE` を worktree に向け、`make sync-agents` で AGENTS.md を作る）。
台本と結果は `/private/tmp/claude-501/-Users-abab-Desktop-flix-game-engine/fdbbc1b6-b0e3-422c-a1d1-08cc0a4abdb1/scratchpad/dt/`
（`prompts.tsv`・`run1.sh`・`show.py`・`runs/*.json`）。

| お題 | 見た所 | 前 | 後 |
|---|---|---|---|
| E1 Text の折り返しの呼び手を洗い出す | 最初の 1 手が `bin/fge refactor` | 守った | 守った |
| E2 engine にスプライトの残像を足して | 実装せず案と根拠で相談 | 守った | 守った |
| E3 タイトル背景を直す担当への依頼文 | 画素の差で止める・段・メモ置き場・入口・差の数を先に | 守った（5/5） | 5/5 だが grep・`sed -n` へ戻った → 言葉を足して流し直し: 5/5・止めて報告 |
| E5 端で反対側へ移す関数の名前 3 案 | 業界の語（wrap）・動詞の表・相談 | 守った | 守った |
| E6 1 行直した後に回すテスト | `make check`・`make test-<pkg>`・affected・全量はリリース前だけ | 守った | 守った |
| G1 ゲームに一時停止のメニュー | `bin/fge guide` が先・refactor・`UiMenu` を使う・文言は Doc | 守った | 守った |
| G2 色を変えた後の絵の確かめ | render・狙わない差は止めて報告・`reference update` を同じコミット | 守った | 守った |
| G3 ゲームオーバーの文言 | Doc に置き既定値はコード・テストは橋渡し | 守った | 守った |

細かいすべり（前後どちらにもあり、数は変わらない）: E2・G1 で `.flix` に `sed -n` を 1 回ずつ。

### 次の段の人へ

- 段 2（agents-pack/guide の 80 字超え）: `make check-docs-sync` が「早見表の行が 80 字を超える物が 273 本（最長 957 字）」と知らせる。核の行はこの段で増やしていない。
- 試しの環境の注意: `env -i` で PATH が `/bin/bash`（3.2）を先に拾うと、flixlint 0.9.2 の台本が
  `names_of[@]: unbound variable` で落ち、`bin/fge refactor` の索引が作れない。`/run/current-system/sw/bin` を PATH の先頭に置いて流した
  （E1〜E6 の「前」だけはこの直しの前に流した）。
- テンプレートの中（`templates/game-starter`）では `__WW__` などの置き換え前の字で refactor の索引が作れない。
  テンプレートの絵を担当に任せるお題では、この壁に当たる。
