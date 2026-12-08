# ノベルのライブエディタ — 遊びながら台本を直す（設計の下書き・第 0 版）

- 日付: 2026-12-08
- 状態: **下書き・人の決め待ち**（§6）。engine の拡張を含むので、決めの後にレビュー役へ通してから作る。
- 人の方向（12-08）: テープ（動画を再生しながら付箋で直す）ではなく、**左で本物のゲームを遊び、右のサイドバーの tiptap で .yarn を直す**。
  プレビューの近くにデバッグの操作（倍速・スキップ・次の選択肢へ）。yarn はややリッチテキスト寄り（名前の補完・立ち絵と表情のプレビューと切り替え）。
  ゲーム画面の上で道具を選ぶと立ち絵の位置をドラッグでずらせる。tiptap の作りは nextcms（https://github.com/ababup1192/nextcms）を参考にする。
- 下調べ: [novel-live-editor.notes.md](novel-live-editor.notes.md)

## 1. 画面（第 2 版・12-08。有名なツールの組み方に寄せて簡単にした）

```
┌ prologue.yarn ▾ ──────────── ⏸ ⏭次の選択肢 ⤵カーソルの行から [1×▾] ──────────── ✓反映済み ┐
├──────────────── ゲーム（iframe） ─────────────────┬──────── 台本（<yarn-editor>） ────────┤
│ [遊ぶ | 編集 F8]  ← 2 つのモードだけ              │ 1 title: prologue                      │
│   編集: ゲームが止まり、物と立ち絵に枠と名前が出る  │ 4 <<show 千夏 smile at=left>> ← 押すと │
│   掴んで動かす → 台本か Doc へ書き戻す            │      表情の吹き出し [smile][sad][…]     │
│              立ち絵                             │ ▶ 千夏: ねえ、聞いてる？ ← 再生中の行  │
│   ┌ 千夏「ねえ、聞いてる？」 ┐                    │ 7 -> 聞いてる                          │
├────────────────────────────────────────────────────┴────────────────────────────────────────┤
│ prologue:5   $love=3  $met=true                                        選択肢まで 2 行      │
└──────────────────────────────────────────────────────────────────────────────────────────────┘
```

| 借りた所 | 元 |
|---|---|
| 区切りは左右 2 枚だけ | Inky |
| モードは「遊ぶ」と「編集」の 2 つ。編集は F8（止めて物を見せる今のデバッグ表示）と同じ物（12-08 人の方向） | このエンジンの F8・Unity の再生中と編集中 |
| 再生の操作は上の真ん中に 1 列だけ | Unity・Godot |
| 表情の欄は常に出さず、選んだ時だけ吹き出しで出す | Figma |
| 今の行・変数は下の帯に文字で | VS Code |
| 速さは選ぶ欄 1 つ | VS Code・Chrome DevTools |

### 1.0 チャプター選択（12-08 人の方向・テープの scenes と同じ役）

- 上のバーの左のファイル名の欄を「チャプター」の選ぶ欄にする。中身は ① `GET /starts`（`App.withStarts` の始まりの名前）② .yarn のノード（`title:`）。
- 選ぶとゲームは `/start` でその頭へ、台本はそのノードへ飛ぶ。ノードの見出しの表示名は vocab.json / story Doc の名前を使う。
- テープの scenes（flow の `mark`）は録った動画の区切りなので、ライブでは Starts とノードで足りる。chapter のタグ（`#chapter:序章`）を足すかは作る時に決める。

### 1.1 編集モード（F8）

- 入り方: エディタの「編集」ボタンか F8。今の F8 と同じく時計が止まり（docs/clock.md）、描いた物の枠（`Annotate.Hit`）が出る。
- 枠には名前と出どころを出す（E4: `cast.chinatsu`・`props.letter`・どの Doc か）。出どころの無い物は灰色で、動かせない。
- 物を押す → 台本のカーソルが、その物を出した行（`<<show>>` / `<<move>>`）へ飛び、表情などの吹き出しが出る。
- 掴んで動かす → 書き戻し先は「この行だけ（`at=` / `x=`）」か「位置の既定（cast.json の slots）」。既定は「この行だけ」。
- 今の F8 の矩形で囲ってチケットを書く道具は、編集モードの中の 1 つとして残す。
- 確かめた（12-08・コードを読んだだけ。web 版を書き出して動かしてはいない）:
  - 今の web 版では F8 は効かない。`App.withDebug` を呼ぶのは机上版の `Main`（`App.debugFromEnv`）だけで、`web/WebMain.flix` は呼ばない（既定は無効）。
    遊ぶループは机上版と同じなので、dev の書き出しで `withDebug(true)` を渡せば止める・巻き戻すは効く見込み【未確認】。
  - 囲んだ注釈の書き出し（チケット）は web では動かない。`App.DevTools.none` / `browser` は `Platform.Annotation` を持たず、doc に「囲んだ注釈は書き出さない」とある。
  - 命令口は動く。`export-web --telemetry` の書き出しは頁の要求を `App.Internal.DevTools.pollPage` → `App.RemoteDebug.handleRemote`（机上版と同じ）で捌くので、
    `/halt` `/resume` `/step` `/state view=scene` `/start` `/starts` が web でも使える。
- 決め（案）: 編集モードはゲームの中の F8 の絵に頼らない。エディタが F8 キーとボタンを受け、`/halt` と `/state view=scene` を流し、枠と名前は Elm が iframe の上の重ねに描く。
  チケットは Go が書く（エディタ経由で保存）。こうすると web の dev 書き出しに足すのは telemetry の口だけで、E5 は要らない。

### 1.2 境目: エディタが直に直す物と、注釈として LLM へ渡す物（12-08 人の方向）

決め方は 1 つ: **値が Doc（JSON）か .yarn の字にあり、走っているゲームが読み直せるなら直に直す。それ以外は注釈にする。**

| 区分 | 何を | 反映 | 例 |
|---|---|---|---|
| A 直に直す | .yarn の字（台詞・選択肢・コマンドの引数）・schema のある Doc の値 | 保存で即（E3 の差し替え → その行から遊び直す） | 台詞の直し・表情・`at=`・位置の既定（slots）・色・秒・音量 |
| B 直せるが遊び直しが要る | 素材の追加と登録（新しい表情の PNG → textures）・Doc の欄を足す | 保存はエディタ、反映は頁の読み直し | 新しい表情を足す |
| C 注釈（LLM へ） | コード（.flix）で決まっている物・出どころの無い物・まだ無いコマンド・手触り | エディタは直さない。チケットに書いて LLM が直す | 「ここで画面を揺らす演出を新しく」「この枠の形を変えたい」「選択肢が出るのが遅い」 |

- 画面での見え方: 編集モードで枠に出どころがある物は動かせる（A）。出どころの無い物は灰色で、押すと「注釈にする」だけが出る（C）。
  台本の中で vocab に無いコマンドは `yarn check` の誤りとして下線を引き、「このコマンドを作ってもらう」で注釈にする（C）。
- 注釈の形は今の F8 のチケット（`debug/annotations/`・`bin/fge tickets`）にそろえ、足すのは次の欄だけ:
  `yarn`（ファイル:行・ノード）・`doc`（Doc のパスと欄）・`rect`（画面の割合）・`shot`（その時のスクショ）・`flow`（そこまでの遊んだ記録）・人の一言。
  LLM はチケット 1 つを読めば、どの場面のどの物の話かが分かる。直し終えたら `bin/fge tickets close`。
- 書くのは Go（web にはチケットを書く口が無い・§1.1）。

## 2. 既にある物（土台）

| 物 | 場所 | 使い方 |
|---|---|---|
| 起動中のゲームの命令口（`/halt` `/resume` `/step` `/state` `/start` `/flow`・ゲームが足す口） | `App.RemoteDebug.handleRemote` | 一時停止・コマ送り・行へ飛ぶ |
| 行へ飛ぶ（`.yarn` の行 → ノードと行 → `/start`） | `go/internal/talk`（`fge talk goto`）・`YarnRunner.startAtWith`・`YarnStorage.withArgs` | カーソルの行から遊ぶ・変数を渡して始める |
| web 版の頁 ↔ 開発機の口（命令 `rd` で上の命令をそのまま流す） | `bin/fge export-web --telemetry`・`bin/fge web-serve`（docs/live-device.md） | iframe の中のゲームを右から操る |
| 台本の木の書き出し・照らし | `bin/fge yarn build` / `check`（Go・速い）・vocab.json の版 2（話し手・変数の表示名） | 保存のたびに build → ゲームへ差し替え・補完の候補 |
| コマンドの引数の型 | `YarnCommands.spec` → vocab.json | `<<show 名前 表情 at=位置>>` の補完と入力の検査 |
| 立ち絵の Doc | `assets/novel.cast.json`（cast・faces・slots・props）・textures の `cast_<名前>_<表情>` | 表情の一覧・サムネ・位置 |
| 描いた物の矩形 | `/state view=scene`（`Annotate.Hit`）・テープの objects | 位置の道具で掴む枠 |
| ゲームの値を外へ（probe） | `GameE2e.probes`・テープ計画の `talkCursor` | 再生中の行をエディタで光らせる・次の選択肢で止める |

## 3. 足す物（案）

### 3.1 engine（汎用・どのゲームでも使える形。**作る前に相談**）

| # | 物 | 形（案） | 汎用である理由 |
|---|---|---|---|
| E1 | 倍速 | 命令口 `POST /speed?x=4`（DEBUG の時だけ・dt に掛ける） | アクションでもパズルでも試遊の早送りに使う |
| E2 | 条件まで早送り | `/step until=probe:<名前>`（probe の値が変わる・真になるまで。上限 `frameCap`）。「次の選択肢」は `until=probe:choices` | 今の `until=sfx` の仲間。「ボスの前まで」「次のウェーブまで」にも |
| E3 | 走っているゲームへ Doc / 台本を差し替える | web 版の dev 書き出しで `POST /reload?doc=<名前>`（本文を body で渡す）。机上版は `App.withDocTable` の F1 読み直しを命令口からも呼べる形に | 全ジャンルの Doc の調整（数値・配置）に効く |
| E4 | 描いた物の矩形を名前つきで返す | `/state view=scene` に「どの Doc のどの項目から来た物か」（`source=cast.chinatsu`）を足す | 位置の道具は RPG の配置・UI の配置にも使える |

### 3.2 ノベル（テンプレ sound-novel-starter・のちのプラグイン）

- probe `talkCursor`（再生中の .yarn の行）・`choices`（選択肢が出ているか）。テープ計画の T1 と同じ物。
- 位置の道具で動かした値の書き戻し先: その行の `<<show … at=>>` / `<<move x=>>` か、cast.json の slots（どちらへ書くかはエディタで選ぶ）。

### 3.3 エディタ（新しい道具: `bin/fge novel edit` ＝ Go のローカルサーバ ＋ 頁）

- Go: ゲームの web の dev 書き出しを配る・.yarn と cast.json を読み書き・保存で `yarn build` → E3 でゲームへ差し替え・命令の中継（web-serve の push の口を流用）。
- 頁の外側は **Elm**（人の決め 12-08・nextcms の admin-ui と同じ形）。Model が正で、台本・cast・再生位置・デバッグの操作・位置の道具の重ねを持つ。
  ゲームの iframe とは postMessage（命令と再生位置）、エディタとは属性とイベントでだけ話す。Elm と wasm の束は Vite で作る。
- エディタ: tiptap v3 を素の TypeScript で書き、Custom Element（`<yarn-editor>`）として Elm に包む。nextcms と同じく React を使わず、NodeView は DOM を直に組む。TS は API を叩かない（URL は Elm が持つ）。
  外とのやり取りは属性とイベントだけ（`doc`・`cast`・`vocab` を渡し、`docchange`・`cursorline`・`facechange` を受ける）。
  nextcms から借りるのは部品の形だけ: `/` の一覧と打った字での絞り込み（block-menu）・InputRule（`-> ` や `<<` でその場で形を変える）・
  知らない行を持ったまま返す Passthrough・カーソルが乗ると原文に戻る atom（math）・素材を id で持ち URL は外から渡す形。
  補完（suggestion）と .yarn との往復は nextcms に無いので、新しく書く。段落とマーク前提ではなく、1 行を 1 つの Node として持つ。
  **.yarn の文字列と往復して 1 字も変えない**（テンプレと手元のゲームの全 .yarn で往復テスト）。
  - ノード（`title:` 〜 `===`）・台詞の行（話し手のチップ ＋ 本文）・選択肢（`->` と字下げ）・コマンド（チップの NodeView。`show`/`hide`/`move` は立ち絵のサムネと表情の切り替え）・コメント。
  - 補完: 行頭で話し手（vocab.json の `from`・cast の label）、`<<` でコマンド名、コマンドの中で引数（表情は cast の faces・位置は slots）。
  - カーソル ↔ ゲーム: 行を選んで「ここから」→ `/start`。ゲームが進むと再生中の行を光らせる（`talkCursor`）。
  - デバッグの操作（プレビューの下）: 一時停止・再開・コマ送り・1/2/4/8 倍（E1）・次の選択肢へ（E2）・カーソルの行から・ノードの頭から・変数の表と書き換え。
  - 位置の道具: iframe の上に透明な層を重ね、`/state view=scene`（E4）の枠を描いてドラッグ → 割合に直して書き戻し → E3 で即反映。

## 4. 順（動く物が出る順・見積は未）

1. L0 調べ: web の dev 書き出しの作り直しの時間・telemetry の口の往復の遅さ・tiptap の往復の当て（nextcms）。
2. L1 左右の頁だけ: `bin/fge novel edit` が iframe（web 版）と、素の textarea の .yarn を並べ、保存 → build → 頭から遊び直し（E3 の最小）。
3. L2 デバッグの操作: 一時停止・コマ送り・カーソルの行から（既存の口だけ）→ 倍速（E1）→ 次の選択肢（E2・probe）。
4. L3 tiptap: 往復テスト → 台詞・選択肢・コマンドの見た目 → 話し手とコマンドの補完。
5. L4 立ち絵: チップのサムネ・表情の切り替え（書き換え → 差し替え → その行から）。
6. L5 位置の道具（E4）と書き戻し。
7. L6 文書・門（`make` の smoke 1 本）。

## 5. テープの扱い（案）

テープの作りかけ（plans/novel-tape-plugins.md の芯・plans/tape/*）は止めて置く。probe `talkCursor` と「行 ↔ 時刻」はこちらでも使うので、その部分だけ L2 で先に作る。

## 6. 人に決めてほしいこと

1. ~~左のゲームの出し方~~ → **web 版を iframe で**（12-08 決め）。
2. 置き場: エディタを engine の道具（`bin/fge novel edit`）にするか、ノベルのテンプレ側か（ノベルはプラグイン化の予定）。
3. 頁の作り: **Elm ＋ tiptap（TS の Custom Element）**（12-08 決め）。残り: node・elm・vite を devbox に足し、出来上がった JS を commit して配るか、毎回 build するか。
4. テープは止めてよいか（§5）。
