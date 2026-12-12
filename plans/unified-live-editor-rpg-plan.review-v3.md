# レビュー 2 回目: `plans/unified-live-editor-rpg-plan.md`（v3.0）

レビュー日: 2026-12-11
前回: [unified-live-editor-rpg-plan.review.md](unified-live-editor-rpg-plan.review.md)（v2.0 向け）
やり方: v3.0 で新しく書かれた主張を実コードと照らして読んだ（テスト・ビルドは回していない）。

## 総評

前回の 14 点は全部、計画のどこかに反映されている。特に次の 4 つは良い:

- Hit を変えずに `objectsJson` で role を求める形
- 全ルートの対応表
- WASM 経路の 4 層目（ゲーム側 JS の検査）
- Slice 1 で縦の 1 本を先に通す順番

点数は **80〜82 点**。ただ、新しく書き足した所に実コードと合わない点が 7 つある。特に A（restart の順番）・C/D（Schema の形）・G（PiP）は、このまま実装すると手戻りになる。

前回の「GET の custom route を遮断すると既存のゲームが壊れないか」は確かめた。`App.onRequest` を使っているのは engine・templates・plugins・bench を通して `novel-stage` だけ（`/dialogue`・`/vars`）。`fge:demo-rd` を受けるのも `engine_web/js/fge-telemetry.js` だけ。§8-3「コード変更ゼロで後方互換」とは矛盾しない。

---

## 必ず直す

### A. `Backlog.restart` を呼ぶ順番が逆（§3.4-1「割込とロールバック」）

- `Plugin.Backlog.restart` は「履歴を捨て、**今出している台詞を最初の 1 行として残す**」関数（`plugins/backlog/src/Plugin/Backlog.flix:63`）。
- 計画どおり「restart してから Modal を開始」すると、残る 1 行目は **Banter の台詞**になる。Modal の 1 行目から `rollback` すると Banter へ戻り、6.2-3 が落ちる。
- 直し方: Modal を `open` した**後**に `restart` する（1 行目が Modal の最初の台詞になる）。あるいは rows を空にする口を足す。
- restart はプレイヤーが見る backlog の表示（それまでの会話の履歴）も消す。既読（`read`）は残るので害は小さいが、「割り込みで backlog の表示が消える」ことを仕様として書いておく。消したくないなら、rows を消さずに「ここより前へは rollback しない」境目の印を Backlog に足す方が筋が良い。

### B. Overlay で選択肢・hold に当たった時の動きが 2 通り書いてある（§3.4-1）

- 「自動スキップ／終了」とあって、どちらか決まっていない。決定論（スクラブ・リプレイ）のために 1 つに決める。
- 勧める決め方:
  - `<<hold>>`（`Wants.WaitOrTap(sec)`）は Overlay では `Wait(sec)` として扱う。待ってから進むだけなので warn は要らない。
  - 選択肢は warn して会話を閉じる（`Closed` へ）。どれかを勝手に選ぶと `$変数` が変わり、作者の意図しない分岐になるため。

### C. Schema フォームの `type` は文字列だけではない（§5.3-2）

`DocField`（`src/engine_world/DocField.flix`）が schema に書く `type` を見ると:

| DocField | schema に書く形 |
|---|---|
| `choice` | `type` が **object** の `{"enum": [...]}`（`"enum"` という字の type は無い） |
| `textList`・`rgb` | `listOf("text")`・`listOf("float")` の形（字ではない） |
| `record` | `type: "record"`（field の中の入れ子 1 段。セクションの `kind: record` とは別物） |
| `keyList` | `widget: "key"`（押して割り当てる UI） |

- §5.3 の「全 type 対応」はこの 4 つを落としている。「`type` が object なら中を見て分ける」と、`widget` を先に見る順番を書く。
- `sprite.schema.json` は JSON Schema（`"type": "object"`・`"integer"`・`"const"`）で、DocSpec の方言ではない。`role: material` のこの手の resource は、フォームに出さず「Edit JSON」か既存の専用エディタへ回す、と書く。

### D. `forest_quest` の `items: list` は DocSpec では作れない（§6.1）

- `DocSpec` / `DocField` は平らな field と入れ子 1 段の `record` しか作らない（`list` / `catalog` のセクションを作る口が無い）。templates でも、生成物の schema に `kind: list` は 0 件だった。
- 直し方の案:
  - `rpg.game.json` は DocSpec の field 形だけにする（`heroSpeed`・`spawnPos: vec2`・`showHitboxes`・`accentTint`・`choice` を 1 つ・`record` を 1 つ）。
  - `enemies` は `Schema.flix` の `catalog` 形で書く（生成物ではない手書きの schema）。こうすると 2 階層形のフォームも同時に確かめられる。
- 6.2-2 の「`list` の編集」も、それに合わせて `catalog` の要素の追加・削除に言い換える。

### E. `/api/vars` の GET が対応表から落ちている・501 は互換を壊す（§4.1）

- 今の `GET /api/vars` は `listNovelDeclaredVars(gameDir)` で**宣言済みの変数一覧**を返していて、novel-editor の変数パネルが使っている（`go/cmd_live_novel.go:148`）。対応表に GET を足す。
- `POST /api/vars`・`POST /api/duck` は今、200 で `{"ok":true}` を返す空の口。これを 501 に変えると、Elm 版（`--kind novel` の旧互換）がエラー扱いする恐れがある。今の 200 のまま残す。

### F. `isMutatingRoute` は止める表ではなく通す表にする（§3.3-2）

- 状態を変える経路を並べる形だと、`/flow`（`?apply=1` で World を差し替える）・`/duck` が今の列に入っていない。プラグインが後から足すルートも漏れる。
- `handleRemoteGet` の custom route への落ち先を無くすなら、表も **GET で通す経路の表**（`/help`・`/state`・`/starts`・`/shots`）にして、それ以外の GET はすべて 405 にする方が一貫する。`GET /render` は HTTP のスレッドで先に答えているので、`open` の中の判定順に注意する。
- 名前も `isReadOnlyGetRoute` のような、通す側の名前にする。

### G. PiP へ iframe を移すとゲームが読み込み直される（§3.3-3・§5.4・6.2-6）

- iframe の要素を別の document（Document PiP のウィンドウ）へ移すと、ブラウザは iframe を**読み込み直す**。WASM のゲームが起動し直し、World・履歴・スクラブの状態は消える。「`window.parent` が自動で替わるので安全」は通信の話としては正しいが、6.2-6 の「PiP 移動後も通信が維持される」は、状態が残る意味では成り立たない。
- 返信は PiP のウィンドウへ届く。そのため、エディタ側は `pipWindow` にも `message` の listener を付ける必要がある（§5.4 は送り先の許可だけで、受け口に触れていない）。
- 決める所:
  - (1) ゲームを PiP に出すのはやめて、エディタのパネル（台詞帯・タイムライン）を PiP に出す。
  - (2) 読み込み直しを受け入れ、移した後に `/start`・`/dialogue` で同じ所へ戻す。
- (1) が単純で、6.2-6 の検証も素直になる。

---

## 詰めると良い

- **`addStatusField` と `withStatusLine` の関係**: 今は、ゲームが `attachLive` の**後**で `withStatusLine` を呼ぶと、novel の `line=`・`vars=` が消える。新しい形では `withStatusLine` は `_legacy` だけを差し替える、と明記する（これで直る）。`novel` は Closed の時も `novel=none` を必ず出す（「値が空の欄は省略」の例外）と書く。UI がモードの切り替えをこの欄で読むため。
- **ライブイベントの生産者は毎フレーム走る**: `/flow` は 1 回で最大 36000 フレーム（`flowFrameCap`）流すので、その間も全部の生産者が走る。flow の間は積まない（またはリングに入れるだけ）と決める。`/scrub` で過去を見てもイベントは巻き戻らない、ということも書く。
- **`/api/ai-memo-counts` は `memoModule` へ**: yarn の担当に入っていると、novel 以外のゲームでメモの件数が出ない。
- **ルートの数**: 対応表は 18 本ある（`/`・`/game/*`・config・meta・docs・doc・schema・flows・yarn・play・graph・vocab・game-file・ai-memo-counts・vars・duck・ai-memos・ai-memos/item）。Phase 1 の「全 15 ルート」と合っていない。
- **Slice 1 が重い**: `keepBackdropOnClose` と `closedBackdropView` は、シナリオ 1（Overlay の台詞トラック）には要らない。Slice 2 へ回す。
- **§8-2 の `bin/flix stat` で `0 effects`** は何を測るのかが分からない。v2.0 から残っているので、消すか、測る中身と合格の数値を書く。

---

## 照らした所

`plugins/backlog/src/Plugin/Backlog.flix`（`restart`）・`src/engine_world/DocField.flix`（`choice`・`record`・`textList`・`keyList`・`rgb`）・`src/engine_world/DocSpec.flix`・`go/cmd_live_novel.go`（`/api/vars`・`/api/duck`）・`App.RemoteDebug.{open, handleRemoteGet, handleRemotePost, flowFrameCap}`・`engine_web/js/fge-telemetry.js`・templates・plugins・bench の `App.onRequest` の利用者・`templates/*/assets/*.schema.json`。
