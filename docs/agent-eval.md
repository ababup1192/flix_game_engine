# agent-eval — 文書で道具の選び方が伝わるかを測る

何も教えていない `claude -p` にお題（依頼の言葉だけ）を渡し、答えに出た道具を正規表現で採点する。
お題は `agent-eval/engine.json`（エンジン共通・配られる）とゲーム固有の `agent-eval/<名前>.json`。
形と採点の決まりは `bin/fge agent-eval --help`。
claude -p は打った場所を作業場にするので、ゲームの外のお題は流す場所を替える: engine のリポだけのお題は
`testdata/agent-eval/engine-repo.json` を engine の根で、ワークスペース（`fge dashboard` が開くフォルダ）のお題は
`testdata/agent-eval/workspace.json` を、`agents-pack/workspace/AGENTS.md` と 1 行の `CLAUDE.md`（`@AGENTS.md`）だけを置いたフォルダで
`<engine>/bin/fge agent-eval --tasks <engine>/testdata/agent-eval/workspace.json` と打つ。

| 口 | いつ | 時間と費用の目安（1 本 約 $0.33・30〜90 秒・3 本並べる） |
|---|---|---|
| `make agent-eval ONLY=<お題>` | 早見表の行とお題を足したとき | 1 本 30〜90 秒・約 $0.33 |
| `make agent-eval-core [REPEAT=3]` | 文書・口の名前を直した前後（**まずこれ**） | 30 題 1 回分 約 10 分・約 $10（3 回分 約 30 分・約 $30） |
| `make agent-eval [REPEAT=3]` | 文書を大きく整理した前後 | engine の 290 題 + ゲームのお題 1 回分 約 $95・1 時間前後（分野の絞りで減る） |
| `make agent-eval-release` | エンジンのリリースの後（ゲームを追随させてから） | 全部のお題 × 3 回 約 $280 前後（旧: 18 題で約 $18）。まず `agent-eval-core` で足りるか考える |
| `make agent-eval-compare A= B=` | 2 回の記録を並べる（何回か流した記録は平均で比べる） | すぐ |

heavy の鍵は取らない。claude -p は返事を待つ間ほとんど CPU を使わないので、鍵を取るとほかの作業場の
check・test・リリースを止めるだけになる。同時に走る claude -p の本数は、いくつの作業場から流しても
マシン全体で 3 本まで（`/tmp/fge-agent-eval.slots/<番号>.lock` のファイルロックで数え、持ち主が死ねば OS が外す・`FGE_AGENT_EVAL_SLOTS` で変える。
Windows はファイルロックが無いので数えず、`--jobs` だけで抑える）。
`bin/fge heavy make agent-eval` と包まない。

費用は claude の `total_cost_usd`（API の値段に換算した額）。サブスクリプションで流す分は、この額の代わりに利用枠を使う。

## 版ごとの記録（agent-eval/history/）

`make agent-eval-release` は全部のお題を 3 回流し、`agent-eval/history/<版>.json`（コミットする）に
お題ごとの点・トークン・ターン・秒の 3 回分と、合計の費用を残す。1 つ前の版の記録と並べた表を出し、
次の物を「下がった」と知らせる（`make status` の 1 行にも出る）。

- 平均点が 15 点以上下がった（2 語のお題で 3 回に 1 回外すと 17 点。1 語のぶれだけでは鳴りにくい）
- 入力トークンの平均が 1.5 倍を超えた（1 本ごとの幅は 2〜3 倍あるので、平均で見る）

`make release` のゲートには入れない。claude を 50 本以上呼ぶので遅く、点にもぶれがある。止める物ではなく知らせる物。
下がったお題が出たら、`debug/agent-eval/v<版>/<お題>.<回>.jsonl` の答えを読み、
原因を「早見表の書き方」「お題の文」「採点の誤り」に分ける。採点の誤りなら正規表現か打ち消しの読み方を直し、
claude を呼ばずに付け直す（回数は記録から読む。日付と走った時間は前の記録を引き継ぐ）:

```
bin/fge agent-eval --tasks agent-eval/engine.json --tasks agent-eval/<ゲーム>.json \
  --label v<版> --rescore --history agent-eval/history --version <版>
```

同じ版の記録が既にあると `make agent-eval-release` は止まる（`use-engine` で開発中のエンジンを向けると、
番号がまだ前の版のままのため）。わざと測り直すなら `OVERWRITE=1`。
失敗した回（10 分の打ち切りなど）は平均に入れず、表と status に「失敗 n 回」と出す。
流す前に claude -p を 1 回だけ軽く呼び、ログインが切れていれば（`OAuth session expired` など）「ターミナルで claude を開いて /login」と 1 行言って止まる（お題を 0 点の列で埋めない）。飛ばすのは `--no-preflight`。

## ぶれの大きさ（0.35.21 で 3 回ずつ流した結果）

- 点: 18 題のうち 16 題は 3 回とも 100 点。外れた 3 回はどれも採点の誤りで、答えは正しかった
  （「使えない」を打ち消しと読まなかった・読んだファイルの一覧に grep した語が並んだ）。直した後は 18 題とも 3 回 100 点。
- 入力トークン: 同じお題でも 1 本ごとに 2〜3 倍の幅がある（例: hud-timer 135k〜396k）。1 回の値で前後を比べない。
- ターン: 幅は ±3 ほど。

0.35.22 で `make agent-eval-release` を初めて通したときは、「下がった」が 3 題出た。外れた 8 回を読むと、
8 回とも答えは正しく、採点の誤りだった（「〜していないか」「手で掛けない」などの打ち消しの読み落とし・
「判断のために読んだファイル」の鍵・お題の正規表現がゲームに実在する名前に当たる）。0.35.25 で直し、
付け直すと 20 題とも 3 回 100 点。**下がったと出たら、直す前に必ず答えを読む**（今のところ、外れの多くは採点の側にある）。

## 本命の採点（0.35.28 から）

答えの JSON に `"choice"`（この依頼で実際に使う物・使う順に最大 4 つ）・`"others"`（関係はあるが今回は使わない物）・
`"read"`（読んだファイル）を書かせ、期待の語と減点の語は **choice の先頭 4 つだけ**に当てる。
others や read にいくつ並べても点にならない（依頼主の決定・2026-10-16）。choice が無い答えは 0 点で「choice が読めない」と出る。
期待の語は choice の 1 つごとに **1 つ目の道具の名前だけ**に当てる（「+」「→」「、」「,」「 / 」「・」「 と 」や括弧の手前まで。
0.35.35 から）。「Timeline.build + withSound + App.withAudio」と 1 つに詰めて 4 つの上限を抜けられないように。
減点の語は 1 つ全体に当てる。期待の語は名前を省かずに書いた形（`App.withHudView`・`ZStack.topLayer`）で当てる。

0.35.27 までは答え全体に当てていた（loose）。答えは本命のほかに関係しそうな道具も並べるので、1 本の答えで
ほかのお題の期待の語まで満たすことが多く（0.35.21 では 1 本あたり 37 個のうち平均 6 個）、「本命を選んだか」を見分けられなかった。

継ぎ目: 0.35.28 からの記録（`"scoring": "strict"`）は、同じ答えを答え全体で数えた点（`loosePoints`）と、
ほかのお題の語がいくつ当たったか（`crossLoose` 答え全体・`crossStrict` choice）も持つ。前の版が loose の記録なら、
比べる表と「下がった」は loose の点どうしで出す（採点を替えただけで鳴らないように）。どのお題の点が採点でどう変わったかは、
`make agent-eval-release` の出力の「答え全体 → 本命」の表。0.35.27 までの記録を付け直すときは `--rescore --loose`。

## お題の分野（topics）

お題に `"topics": ["3d"]` のように分野を書くと、そのゲームの分野（AGENTS.md の見出しの `topics=`・元は project.json の
`agentDocs.topics`）に重なる時だけ流れる。値は `3d`・`3d-perf`・`2d-pixel`・`2d-smooth`・`novel`・`web`・`web-publish`・`tools`
（`agentdocs.Names`）。複数書くと「どれかが重なれば流す」（`["3d","web"]` は 3D だけのゲームでも流れる）。
書かない物は共通で、どのゲームでも流れる。`["all"]` のゲームには全部が流れる。

- 付けるのは分野がはっきりした物だけ。3D の絵（glb・ポストスタック・点光源）は `3d`、ブラウザ版の書き出しと実機は `web`、
  ノベル（yarn・`<<…>>`）は `novel`、ドット絵は `2d-pixel`。迷う物・どの分野のゲームにも要る物（refactor・heavy・Timeline・Doc）は付けない。
- `--only`（と `make agent-eval ONLY=…`・`agent-eval-core`）で名指ししたお題は、分野が合わなくても流れる。
  分野の絞りを頼りに全部を流す時と、名指しで流す時では対象が変わる。
- 付けた数は `python3 -c` などで `"topics"` を数える（engine.json は 290 題のうち 156 題）。

## 迷いのお題（似た口のどちらを選ぶか）

早見表の 1 行を引けたかではなく、**名前が似た口・古い口が残る口のどちらを選ぶか**を測るお題。`expect` に正しい方、`avoid` に取り違えやすい方を書く。

| お題 | 正しい方 | 取り違えやすい方 |
|---|---|---|
| place-center-box | `RawDraw.boxAt`・`Render.atCenter`（中心置き） | `Render.at`（左上置き） |
| turn-item-fraction・rotate-vertices-turns | `Render.turned`・`Render.rotated`（1 周 = 1.0） | `Rot2.fromRadians`・`Vec2.rotated`（ラジアン） |
| px-sprite-draw | `PxSprite.draw`・`drawQuad` | 旧い Drawable の `Sprite` |
| clock-sounds-on-clock | `Timeline.soundsOnClock` | `soundsBetween`・`soundsSince`（消えた名前。lint の clock-old-sounds） |
| poststack-2d-flicker | `App.withPostStack` と `PostStack.withBloom` | 廃止したパラメータ専用 API |
| headless-gif-full | `HeadlessRender.renderGifFull` | `SoftRaster` を直に呼ぶ |
| num-trig-circle | `Num.sin`・`Num.cos`・`Num.tau` | `PortableMath.*` |
| mixed-fish-coral-3d | 魚は `MultiMesh3d.build` または `animated`、珊瑚は `instances`・`Scene3d.placeMany` など | 片方の配置だけ答える |
| ordinary-fixed-3d | `Scene3d.meshInstance` と `withName` | 回転や名前だけで手動グループを作る |
| fixed-placement-table-3d | 種類と位置の表を `Scene3d.placeMany` へ | 手動で区画や描画方法を決める |
| static-group-key-removal | `Scene3d.staticGroup` と `withoutItems` | 除外キーを指定できない配置 |
| gpu-motion-3d | `MultiMesh3d.animated` | CPU で行列を毎フレーム更新する |
| light-pool-center | `Render.lightAt`（1 枚もの） | `Render.glowAt`（同心円の輪） |

`static-group-many-buildings` では通常の `instances` と区画ごとの `staticGroup` のどちらも認める。自動採点で確認できるのは選んだ API まで。回答の内容を比較するときは、距離順の並べ替えで固定物のリスト位置が変わることと、順序を保てば自動バッチを使えることも確認する。

足す時の決まり:
- prompt は依頼の言葉だけ（正解の名前を入れない）。決め手になる条件（「中心の座標」「1 周の何割か」「前のコマから今のコマまで」）は言葉で書く。
- `avoid` の語は、答えの choice の 1 つ全体に当たる。「X は使わない」と書いた行は打ち消しとして数えないが、
  `Render.at` のように別の名前（`Render.atCenter`）の頭に当たる語は `\b` で切る（Go の正規表現に先読み・後読みは無い）。
- 名前は今の engine にある物だけ（`bin/fge refactor search <語> --cached`）。改名が決まった・進行中の名前は expect に使わない
  （直す時にお題も直す手間が増え、旧名・新名どちらの答えも誤りに見える）。
- 足したら、正しい答えの文に `expect` が全部当たり `avoid` が当たらないこと、間違いの文に `avoid` が当たることを python の `re` で確かめる
  （claude は呼ばない）。`bin/fge agent-eval` にお題の検査だけの口は無い。

## 小さな組（前後を比べる用）

`agents-pack/agent-eval/core.ids`（ゲームでは `agent-eval/core.ids`）に、全部の中から 30 題の id を並べてある。
迷いのお題 10・各分野の代表（3D・ブラウザ版・ノベル・ドット絵・音）・早見表に無い共通のお題・refactor の口の代表。
お題の写しは作らず、本体は engine.json の 1 つだけ。

```
make agent-eval-core                      # 30 題を 1 回。約 10 分・約 $10
make agent-eval-core LABEL=前 REPEAT=3    # 3 回流して平均で比べる（約 $30）
# 直した後
make agent-eval-core LABEL=後 REPEAT=3
make agent-eval-compare A=前 B=後
```

- 中身は `make agent-eval ONLY=<core.ids の id をカンマでつないだ物>`。分野の絞りは外れるので、3D やブラウザ版でないゲームは
  `core.ids` のその行を消して流す。
- 組を入れ替えたら、前後を比べる記録は組が同じ物どうしにする。
- 1 回の値でぶれる（入力トークンは同じお題で 2〜3 倍の幅）ので、`REPEAT=3` で平均を見る。点が下がったお題は直す前に答えを読む。

## 点が見ていない物（読むときの注意）

- 減点の語は、同じ行に `unless` の語も出たらその行を数えない（道具の説明の行で減点しないため。例: use-engine-temp の
  「use-engine が local.mk を書き換える」）。打ち消しの「〜していないか」「X を消す」「呼ぶと鳴る」「手で掛けない」は、
  当たった語の後ろの同じ節の中だけで見る（「ずらして揺れを消す」のような、古い書き方を選んだ行の減点まで消さないため）。
- **早見表をなぞる測りになりやすい**: お題の多くは早見表の 1 行と同じ言葉で答えが出るので、点は「早見表の行を引けたか」に寄る。
  早見表に無い道具を module-index だけで探すお題（enemy-chase-grid・battle-log-scroll・dialog-line-count）の点を別に見る。
- 記録（history）の `docs` は、流したときの AGENTS.md と AGENTS.local.md の印（sha256 の頭 12 字）。点やトークンが動いたら、
  エンジンとゲームのどちらの文書が変わっていたかをここで見分ける。
- 書いたコードの出来は見ない。書かせて確かめるのは手で（`make check`・`bin/fge forbid`・lint z-table）。
