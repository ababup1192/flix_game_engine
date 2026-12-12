# レビュー: `plans/unified-live-editor-rpg-plan.md`（v2.0）

レビュー日: 2026-12-11
やり方: 計画の主張を実コードと照らして読んだ（テスト・ビルドは回していない）。

## 総評

全体の方向は良い。単一の iframe の周りに文脈で切り替わるインスペクタを置く形、Web Components をそのままホストする案 A、`Hit.kind` に手を付けない方針、スクラブ 2 系統の役割分け、の 4 つ。
ただ、実コードと照らすと前提が食い違っている所がいくつかある。点数を付けるなら **65〜70 点**。下の「必ず直す」7 点を直せば 85 点前後まで上がる見込み。

---

## 必ず直す（実コードと食い違っている・穴がある）

### 1. Schema フォームが、今ある schema.json の形を前提にしていない（§5.3）

- templates の `*.schema.json` を数えると、`kind` の内訳は `"field"` 264 件・`list` 25・`record` 12・`catalog` 9。中心は `DocSpec.writeSchemas` が書き出す平らな `field` 形（`group`・`order` 付き）。
- `type` も `text`・`vec2`・`grid`・`json` に加えて、JSON Schema 風の `object` / `string` / `number` が混ざっている。
- 「`Schema.flix` の 2 階層だけを描く」では game-starter の Doc がフォームに出ない。`field` 形と `group`/`order` の並べ方、`text`・`vec2` の扱いを足す。
- §6.1 の `rpg.schema.json` も手で書かず、`DocSpec` から生成する流儀に合わせる（schema.json の頭に「手で直さない」とある）。

### 2. `editor.resources` は `path` ではなく `pattern`（glob）（§4.2）

- `"pattern": "assets/*.shader.json"` のように 1 行が複数の Doc を指している（`templates/game-starter/project.json`）。
- `/api/docs` は glob を展開して一覧を作り、許可の判定も「どれかの pattern に合うか」にする必要がある。
- 複数 Doc を扱うなら `/api/schema?path=` も要るが、計画に書かれていない。

### 3. 今の Go サーバのルートが統合後にどこへ行くか書かれていない（§4.1）

- 今は game 用（`go/cmd_live.go`: `/api/meta`・`/api/schema`・`/api/doc`・`/api/flows`・`/api/ai-memos`）と novel 用（`go/cmd_live_novel.go`: `/api/config`・`/api/yarn`・`/api/play`・`/api/vars`・`/api/graph`・`/api/vocab`・`/api/game-file`・`/api/ai-memo-counts`・`/api/duck`）の 2 本のサーバに分かれている。`/game/` も両方にある。
- 登録表が doc / yarn / ai-memos の 3 つだけだと、残りのルートと、live-editor が実際に読んでいる `/api/meta` の行き先が決まらない。全ルートの対応表を付ける。
- `/api/config` は今 novel 用のサーバにしかない。「既存互換」と書くなら、game 用で `/api/meta` を残すのか `/api/config` へ寄せるのかを書く。

### 4. Web（WASM）経路のセキュリティが抜けている（§3.3・§9-5）

- 書き出したゲームの受け口 `engine_web/js/fge-telemetry.js` は、`message` を受けた時に `ev.source` も `ev.origin` も確かめず、返信も `window.parent.postMessage(..., "*")` で送っている。そのため、ゲームを iframe に入れた**どのページからでも** `POST /doc` などを送れて、状態も読めてしまう。
- WASM では命令が HTTP を通らず `App.Internal.DevTools.pollPage` から `App.RemoteDebug.handleRemote` に入るので、HTTP 405 の仕組みは効かない。
- 直し方:
  - メソッドの判定表を `App.Internal.LiveDebug` の純粋な表として 1 つ持ち、`App.RemoteDebug.open`（HTTP の 405）と `handleRemote`（`error: 405` を返す）の両方から引く。
  - 「3 層セキュリティ」に、ゲーム側 JS の `ev.source === window.parent` と origin の検査、返信先の origin 指定を 4 層目として足す。
  - PiP へ iframe を移すと `window.parent` が PiP のウィンドウに替わる。ゲーム側の返信先がどう変わるかも §5.4 に書く。

### 5. `Hit.role` を足すと既存のコードが壊れる（§2 の図と §3.1 が食い違っている）

- `Annotate.Hit` は pub の record alias で、欄の組み立てが 13 か所ある（test 含む）。欄を足すとそれが全部壊れる。
- §3.1 の本文どおり、`role` は Hit には持たせず、`objectsJson` の中で `zIndex` と層の z 範囲（`Annotate.toTable`）から求める。図の「Hit.role 非破壊追加」は消す。
- 今の `App.Internal.LiveDebug.objectsJson` は注釈の文脈（層の表）を受け取っていないので、そこへ渡す配線が要る。
- `Entity` と `Stage` を何で分けるかが決まっていない。背景（`shader` と全面の `box`）は今 `objectsJson` で除いているので、`Stage` が出てこない可能性がある。

### 6. `NovelStage` の設計に穴が 3 つある（§3.4）

- **`dialogueEvents` の型が合わない**: 計画の `App.addLiveEvents(NovelStage.dialogueEvents)` は `{before: w, after: w}` を受け取る形だが、`dialogueEvents` は Stage を取る。`dialogueEventsOf(access: LiveAccess[w, c, ext])` のように、World から Stage を引く口が要る。
- **割り込みとロールバック**: Overlay を止めて Modal を始めても、backlog は 1 本のまま。Modal の 1 行目から `rollback` すると、Banter の行まで戻ってしまう。境目に印を付けるか、割り込み時に backlog を切る。Overlay で実行済みのコマンド（`give_item` など）の効果を残すかどうかも書く。
- **Overlay の中の選択肢と `<<hold>>`**: 自動で送る Overlay で `options` や `Wants.WaitOrTap` に当たると、そこで止まったままになる。「Overlay では選択肢を禁止して warn する」のように決めておく。
- **`keepBackdropOnClose`**: `toJsonWith` / `fromJson` の closed の形と `toBox`（今は Closed から常に `Plugin.Backdrop.empty()` を作る）・`fromBox` を直さないと、セーブ・ロードで背景が消える。
- `ActiveRec` に `presentation` を足すなら、`RunBox` と `toBox` / `fromBox` にも通す。Overlay 専用の自動送りタイマーの状態も、どこに持つかを書く。

### 7. §3.3 の `/doc` の互換と GET の遮断は、半分が実装済み

- `App.RemoteDebug.remoteDoc` は「ゲームの `/doc` があって body が空ならそちらへ回す」をすでに実装している。新しく要るのは warn だけ。
- `/halt`・`/scrub` などは今でも `handleRemotePost` でしか受け付けず、GET で来たら custom route（`handleRemoteFallback`）へ落ちるだけ。実際に遮断が要るのは「GET で来た custom route」だけで、計画は作業量を多く見積もっている。

---

## 詰めると良い（設計の判断が要る）

- **`RemoteDebug.flix` はすでに 1200 行ちょうど**で、1 行も足せない。Phase 0a の最初の作業を「今ある分岐を `LiveDebug` へ移して余白を作る」にする。
- **`/state?view=events` に `since=<frame>` が無い**ので、140ms ごとに全部の配列を返すことになる。Annotate に積むイベントの上限（リングバッファ）も書かれていない。`App.RemoteDebug.View` enum に case を足すと、外での網羅 match に影響する可能性もある。
- **`LiveEventCategory` が 3 つで閉じている**と、プラグインが種類を足せない（プラグインは汎用の形で、という方針に反する）。`case Custom(String)` を足すか、プラグインが登録できる形にする。§3.2 の「`Closed` イベント」も定義がない（`Dialogue` の id の決まりとして書く）。
- **Replay の 120f スナップショット（Phase 0b）は 6.2 のどのシナリオでも検証されていない。** `Replay` にはすでに `Anchor[w]` があり、`Spec[d, w]` の `d` に Eq も無いので、`docGen` は呼ぶ側が渡す形になる。今回の範囲から外して別の計画にするのを勧める。
- **`addStatusField` の出力形が決まっていない**（`novel=modal line=… vars=…` を 1 行に `key=value` で並べるのか）。今の `NovelStage.liveStatusLine` は `App.appendStatusLine` で `line=`・`vars=` を出していて、novel-editor はその字を読んでいる。互換のための形を明記する。
- **UI の文言**: 「台本を広げる」「台本で開く」は独自の言い回し。アイコンか一般的な語（Focus mode・Open in script など）にする。UI のデザインは Codex に頼み、こちらは確かめ役に回る流れも計画に入れる。
- **規模**: 3 リポジトリ・7 フェーズを一度に計画している。Phase 0a → 1 → 2 の「Overlay の台詞トラックが下に出るだけ」の縦の 1 本を先に通し、そこで 6.2 の 1 番を見てから残りに入る方が手戻りが小さい。

---

## 補足

- `bin/fge refactor` は `plugins/novel-stage` を索引に入れていなかった（`search NovelStage` が 0 件、`outline` も読めない）。そのため NovelStage.flix だけは直接読んだ。refactor がプラグインを索引に入れないのは別に直す価値がある。
- 照らした主な所: `Annotate.Hit`・`Annotate.Context`・`App.withStatusLine`・`App.appendStatusLine`・`App.onRequest`・`App.withAnnotationContext`・`App.RemoteDebug.{open, handleRemote, handleRemoteGet, handleRemotePost, handleRemoteFallback, remoteDoc, remoteScrub, remoteState}`・`App.Internal.LiveDebug.{objectsJson, stateHeader}`・`App.Internal.DevTools.pollPage`・`Replay.{State, Spec}`・`plugins/novel-stage/src/Plugin/NovelStage.flix`・`go/cmd_live.go`・`go/cmd_live_novel.go`・`go/internal/docshape/docshape.go`・`engine_web/js/fge-telemetry.js`・`templates/*/assets/*.schema.json`・`templates/game-starter/project.json`。
