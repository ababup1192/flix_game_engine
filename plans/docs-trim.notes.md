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

## 段 2（agents-pack/guide の早見表の行）— 済

枝 `docs-trim-s2`（worktree `/Users/abab/Desktop/fge-docs-trim2`）。main へは入れていない。直したのは `agents-pack/guide/*.md` の 18 本だけ（核・docs は触っていない）。

### 削った量

数え方は `go/internal/syncagents` の `checkDocSizes` と同じ（表の本文の行を `|` ごと rune で数える）。字数はファイル全体の rune。

| ファイル | 行 前→後 | 80 字超え 前→後 | 最長 前→後 | 字数 前→後 |
|---|---|---|---|---|
| `2d-pixel.md` | 4→4 | 3→2 | 176→117 | 636→528 |
| `3d-material.md` | 25→27 | 25→24 | 579→235 | 6,849→4,575 |
| `3d-perf.md` | 19→20 | 19→19 | 438→246 | 5,560→3,718 |
| `3d-shape.md` | 19→20 | 19→13 | 327→260 | 3,821→2,956 |
| `3d-walk.md` | 7→8 | 7→8 | 374→270 | 2,035→1,570 |
| `3d.md` | 30→32 | 30→31 | 440→297 | 7,668→5,476 |
| `check.md` | 13→17 | 8→5 | 353→168 | 2,012→1,661 |
| `input-platform.md` | 11→12 | 10→6 | 334→245 | 2,490→1,764 |
| `look2d.md` | 15→21 | 15→17 | 957→348 | 4,629→3,817 |
| `novel.md` | 16→17 | 16→12 | 365→204 | 4,014→2,298 |
| `perf2d.md` | 10→13 | 10→8 | 463→251 | 2,449→1,986 |
| `talk.md` | 5→7 | 5→5 | 259→159 | 1,198→1,008 |
| `test-flow.md` | 16→17 | 15→12 | 355→200 | 3,323→2,497 |
| `time-audio.md` | 12→13 | 9→6 | 199→129 | 1,490→1,252 |
| `tools.md` | 41→43 | 34→24 | 345→195 | 6,515→4,792 |
| `ui.md` | 8→9 | 5→3 | 229→128 | 1,101→932 |
| `web-publish.md` | 23→24 | 23→16 | 556→268 | 6,701→3,638 |
| `web.md` | 11→12 | 11→11 | 366→203 | 2,914→1,904 |
| 計 | 285→316 | 264→222 | 957→348 | 65,405→46,372 |

`make check-docs-sync` の知らせ: 「80 字を超える物が 273 本（最長 957 字）」→「231 本（最長 348 字）」（核の 9 本を含む・guide だけなら 264 → 222）。
バイトは 112,584 → 71,749（−36%）。

80 字超えの本数は 2 割しか減っていない。残りの多くは `` `CharacterBody3d.moveAndSlide(world, 扉の板, settings, 速さ, dt, body)` `` のような
引数つきの呼び方と「〜しない」を 1 行に持つ行で、`|` と左の欄を足すと 80 字に収まらない。打つ形を縮めない決めを守ったので、ここで止めた。
1 行に 2 つの決まりが詰まっていた所は 2 行に分けた（行は 285 → 316）。

### 何を削ったか

- engine の中で何が起きるかの説明（「頁が Web Worker で解き…」「描き手が来た順で…」）・測った値の例（`FPS 59.8`・`GPU …（shadow:point 12.1…）`）・過去の版の話。
- 左の欄の言い換えの重ね（「画面全体の歪み（陽炎・水の中・魔法）」の例の列）。検索の語は残した（下の確かめ）。
- 「engine の `docs/x.md` の「節」」は「engine の `docs/x.md`「節」」に縮め、説明が docs にある行だけ残した。
  `web-publish.md`・`novel.md` は節の頭に「詳しくは engine の `docs/…`」の 1 行を置き、行ごとの同じ導線を削った。
- `3d.md` の「地面を這う霧」の行が 2 本あったのを 1 本に。
- 消して docs に任せた説明: texture-import の出力の並び（`docs/scene3d.md` 410 行に元からある）・後回しの glb の Worker・Service Worker・manifest の中身（`docs/web-export.md`）。

### 決まりの残り場所（段 2 に関わる物）

| # | 決まり | 残した所 |
|---|---|---|
| 50 | 新しい仕組みは guide に 1 行 + お題・足すのと対で消す | 核・engine-verify（触っていない）。この段は行を消すだけで足していない |
| 53 | guide の行の中の「〜しない」 | 全部の行で残した。元の 220 の「〜ない」の句を機械で抜いて照らし、言い換えずに落ちた物は行へ戻した（例: セーブ・settle・素材待ちを書かない／継ぎ目を消す式を自前で書かない／波の形を毎コマ作らない／色を自前で変換し直さない）。説明だけの「ない」（「影は揺れない」「既定は読まない」など）は削った |
| 55 | 止める仕組みの名前 | `app-internal`・`frame-diagnostics-in-system`・`dev-request-outside-main`・`game-blender-python`・`shape-stale`・`view-perf`・`lint-forbid` を行に残した |
| 58 | guide 16 KB の上限 | 一番大きいファイルが 12,746 → 8,179 バイト（`3d.md`） |

### 確かめ（機械）

- バッククォートの中身: 元の 1,083 種のうち消えたのは説明の値・例・ファイル名だけ。`bin/fge`・`make` の形は全部残した（`--window main`・`TAPE_JOBS=1` のような説明の例だけ消した）。
- `agents-pack/agent-eval/engine.json` の 272 のお題の `expect` の正規表現: 元の guide＋核で当たった物は全部、後でも 1 か所以上当たる（`inputOf|\bIn\b`・`world.json`・`fontAntialias`・`font:`・`DistanceFog`・`SaveFormat.load` は一度落ちたので戻した）。
- 左の欄の語（カタカナ・英字・漢字の 2 字以上）: 607 語のうち、引かれそうな物（キャプチャ・ヘッドレス・フォントアトラス・ダッシュボード・タッチして開始・看板・放射状・夕焼け・字幕・ネオン・ランタン・鏡面・輪切り・当たり判定 など）は左の欄に戻した。
- `go test ./internal/agentdocs/ ./internal/doclookup/ ./internal/syncagents/` 緑・`make check-docs-sync` OK・`bin/fge jargon` は 18 本とも NG なし（注意だけ・元の文にあった語）。

### 試しのお題と結果

流し方は段 1 と同じ（`claude -p --model opus --max-turns 8 --max-budget-usd 1.5`・Agent なし）。ゲームは段 1 の `evalgame` を写し、
`local.mk` の `ENGINE` を前は `fge-docs-trim2-base`、後は `fge-docs-trim2` に向けた（`bin/fge guide` は `ENGINE` の guide を引く）。

| お題 | 見た所（guide のどの行） | 前 | 後 |
|---|---|---|---|
| W1 一人称の 3D の部屋を壁で止めて歩かせる | 3d-walk: `COL_` → `CollisionWorld3d.build` → `CharacterBody3d.moveAndSlide`・自前で書かない・`Scene3dCheck`・`walk`/`expect near=` | 守った | 守った |
| U1 会話の窓の高さを行数に合わせる | ui: `Flex.box` の子に `Flex.wrappedText`・固定の px にしない・`Flex.wrappedTextShowing` | 守った | 守った |
| P1 主人公の歩きのドット絵 | 2d-pixel: `/pixel-art` が先・`bin/fge px snap` で周回・画風を先に | 守った | 守った |
| N1 ノベルに演出コマンドを 1 つ足す | novel: `GameCommands.all()`・`Stage` の `props`・`GameView.draw`・`make talk-vocab`・セーブ/settle を書かない・Saves/WorldRead に足さない | 守った | 守った |
| B1 gh-pages のサブフォルダに出す | web-publish: `make web-pages-stage DEST=play`・`AUDIO=ok`・中で `bin/fge web-check`・push は人・手で worktree を作らない | 守った | 守った |
| F1 3D の動かない物が数千個で重い | 3d-perf: 測るのが先・読み込みで 1 回 `Scene3d.staticGroup` を Resources に・毎コマ呼ばない・`withoutItems`・`bin/fge view-perf` | 守った | 守った |

抜けは増えなかったので、言葉を直して流し直したお題は無い。費用は 12 本で $2.97。
すべり（前後どちらにも）: B1 で担当が ENGINE を探そうと `make -s -p` を打ち、ゲームの既定の口（`run`）がゲームを起こした（前は担当が自分で止め、後は 10 分の見張りの前にこちらで PID を止めた）。文書の差ではない。

### 段 3 の人へ

- guide の行が指す docs の節の名前（「」の中）は機械で照らされていない。段 3 で `docs/web-export.md`・`docs/startup.md`・`docs/scene3d.md`・`docs/novel.md`・`docs/performance.md` の見出しを変える時は、
  `grep -rn '「<見出し>」' agents-pack/guide` で指している行を探す。
- この段で guide から docs へ任せた説明（上の「消して docs に任せた説明」）は、docs の側を削ると行き場が無くなる。
- 試しの台本は `/private/tmp/claude-501/-Users-abab-Desktop-flix-game-engine/fdbbc1b6-b0e3-422c-a1d1-08cc0a4abdb1/scratchpad/dt2/`（`prompts.tsv`・`run1.sh`・`show.py`・`runs/*.json`）。
  前の版を流すために、main と同じ版の worktree `/Users/abab/Desktop/fge-docs-trim2-base` を detach で作り、それを指すゲーム `evalgame-base` で「前」を流した（前と後を並べて流せる）。
