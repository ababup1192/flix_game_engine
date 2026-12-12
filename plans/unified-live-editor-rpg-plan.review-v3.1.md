# レビュー 3 回目: `plans/unified-live-editor-rpg-plan.md`（v3.1）

レビュー日: 2026-12-11
前回: [unified-live-editor-rpg-plan.review-v3.md](unified-live-editor-rpg-plan.review-v3.md)（v3.0 向け）
やり方: v3.1 で変わった所を実コードと照らして読んだ（テスト・ビルドは回していない）。

## 総評

前回の A〜G と補足 6 点は全部入っている。特に次の 3 つは良い:

- restart を Modal の `open` の後に呼ぶ順番
- GET で通す経路の表への切り替え
- PiP をやめて同じ document の中のポップアップにしたこと

点数は **87〜88 点**。下の「直す」3 点は小さく、計画の文を直すだけで済む。直せば Slice 1 に入ってよい。

確かめて問題が無かった所:

- `Backlog.restart` は Modal の `open` の後に呼べば、1 行目が Modal の台詞になる。Modal の頭がいきなり選択肢で台詞が無い時は rows が空になるが、それでも Banter へは戻らない。
- 通す GET の表（`/help`・`/state`・`/starts`・`/shots`）は、今の送り手と合っている。Go・engine_web・2 つの UI リポを通して、RemoteDebug へ送る GET は `/state` と `/diag` だけ。
- DocSpec で `difficulty: choice`・`camera: record`・`spawnPos: vec2` は作れる。

---

## 直す

### 1. list の欄の鍵は `"listOf"` ではなく `"list"`（§5.3-2 ②）

- `DocField.listOf` が書くのは `{"list": "text"}` の形（`src/engine_world/DocField.flix:110`）。計画の `{"listOf": ...}` のまま実装すると、どの欄にも当たらない。
- `keyList` は `{"list": {"enum": [...]}}` と `widget: "key"` の組。①で widget を先に見るので、②より先にキー割り当ての UI に当たる。この順番で正しい。
- `{"list": "float"}` は `rgb` 専用ではない（`templates/game-starter-3d/assets/look.schema.json` にも出てくる）。schema からは 3 つの数の色と区別できないので、「数の並び」の入力として描くと書く。色の入力にしたいなら、`DocField.rgb` に widget を足す話になる（engine の変更なので別途相談）。

### 2. `events=` の字で `:` が 2 通りの意味になる（§3.2-2）

- 区切りに `frame:category:id` を使うと決めている一方で、予約の id `"dialogue:closed"` が `:` を含んでいる。台詞のイベントの id も `file:line` にするなら同じことが起きる。たとえば `120:Dialogue:dialogue:closed` は、どこまでが id なのか読めない。
- v2.0 にあった「URL エンコードする」が v3 で落ちている。次のどちらかを決める。
  - (1) `events=` の id を英数・`_`・`-` だけに限る（`dialogue_closed`。行の位置は JSON 側にだけ載せる）。
  - (2) id を URL エンコードして出す。
- 字を読む UI が単純になるので、(1) を勧める。

### 3. §1.1-4 の文が実態と合っていない

- 「`DocSpec.writeSchemas` が出力する `kind: "field"` … および `list`/`record`/`catalog` の両形式」とあるが、DocSpec が出すのは field 形だけ。`list`/`record`/`catalog` は `Schema.flix` の手書きの schema にしかない。§5.3・§6.1 は正しく書かれているので、§1.1 だけ合わせる。

---

## 詰めると良い（実装の時に決めれば足りる）

- **`/diag` は `handleRemote` より先に答えている**: WASM では `App.Internal.DevTools.pollPage` が `answerDiag` で `GET /diag` を先に答えてから `handleRemote` を呼ぶ（`go/cmd_webtelemetrycheck.go` が使っている）。405 の判定は計画どおり `handleRemote` の中に置き、`fge-telemetry.js` や `pollPage` の頭へ移さない。移すと `/diag` が 405 になる。
- **リングの 256 件を超えた時**: `since=<frame>` より後に 257 件以上あると、間が抜けたことを UI が知る手が無い。応答に `truncated: true`（または一番古い frame）を載せる。
- **Overlay で選択肢に当たった時に閉じる口**: 判定は `Conversation.tick` / `advance` の後に「Overlay かつ `view#options` が空でない」で見ることになる。会話を外から閉じる口が `Plugin.Conversation` にあるかを先に確かめる（無ければ足すのは plugins 側の変更）。
- **Modal の間に来た Overlay を黙って捨てる**: 呼んだゲームは捨てられたことを知る手が無い。`openAs` が `Log.warnThen` を出すか、開いたかどうかを返す形にする。
- **WASM のゲームへの Doc の反映**: デスクトップは `watchFile` でファイルの変更を拾うが、WASM はファイルを見張れないので、ゲームへの `POST /doc`（メモリの上書き）も要る。UI の順番（`POST /api/doc` が 200 → ゲームへ `POST /doc`。409 の時はゲームへ送らない）を §5 に 1 行書く。

---

## 照らした所

`DocField.listOf`・`DocField.Internal.keysMeta`・`DocField.{choice, record, vec2}`・`Plugin.Backlog.restart`・`App.Internal.DevTools.{pollPage, answerDiag}`・`go/cmd_webtelemetrycheck.go`・Go・engine_web・flix-game-live-editor・flix-novel-editor の中の `"GET /…"` の送り手・`templates/*/assets/*.schema.json` の `"list"` の欄。
