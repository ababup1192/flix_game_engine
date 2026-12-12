# engine-live-perf-extraction-plan v3 再レビュー

v3 はまだ実装に入れないので **NO-GO** です。CRITICAL は 0 件ですが、MAJOR が 6 件、MINOR が 8 件残っています。ただし Phase 0 と Phase 1-1 は今のまま着手してかまいません。

テストと描き出しは回していません。refactor の索引でコードを読んで確かめた結論です。plan モードなので、このレビューは `~/.claude/plans/plans-engine-live-perf-extract-encapsulated-wreath-…md` に書きました（`plans/…review-v3.md` には書いていません）。

## 1. v2 の指摘が塞がったか

| 指摘 | 状態 |
|---|---|
| N3・N6・N9・m1・m3・m4・m5 | 塞がっている（細かい穴は MINOR に書いた） |
| N2・m2 | 形は塞がったが、直し方に問題がある（M5） |
| N5 | 採用案 (a) が成り立たない（M2） |
| N7 | 前提が実コードと違う（M3） |
| N8 | 巻き戻す範囲が足りない（M6） |
| N10 | 応答を返す時機に穴がある（M1） |
| m6 | 置き場所の選び方が逆（M4） |
| N1・N4 | 方針はよいが、細部が決まっていない（MINOR） |

## 2. MAJOR

**M1（N10）「次の 1 コマを測って返す」は、一時停止中に応答が返らない**
- `RemoteDebug.remoteDoc`（`App/RemoteDebug.flix:838`）は、その場で `ok doc=` を返しています。
- 次のコマまで応答を待たせると、F8 などで一時停止している間は update が回らないので、応答がいつまでも返りません。
- エディタ側の `bridge.ts` の `patchDoc` は 1200ms で打ち切るので、時間切れになると「パッチ失敗」と見なされます。1200ms を超える重い作り直しでも同じことが起きます。
- **直し**: `ok doc=<path> ms=<applyDocMs>` はその場で返します。次のコマの updateMs と buildMs は status 欄（例 `docCost=<seq>:<ms>`）で後から出し、エディタは seq で突き合わせます。

**M2（N5）`Quality.Auto` では `racePostMobile` と同じにならない**
- `PostStack.resolveQuality`（`PostStack.flix:483`）の doc には「読む点の数と描き先の大きさだけを変え、値の意味は変えない」とあります。Auto は小さい画面で Low に下げるだけです。
- `racePostMobile`（`Main.flix:504`）は、bloom・vignette・color grade・放射ブラーのカスタムパス・FXAA をすべて外しています。
- このため (a) を採ると、スマホは今より重くなります（bloom の縮み 1/4 に加え、5 点×3ch のブラーと FXAA が残る）。
- 次のどれかに決め直す必要があります。
  - (b) `stackOf` に SizeClass を渡す口を足す（エンジンの拡張なので要相談）。
  - Low の意味を「重い Pass を外す」まで広げる（全ゲームの Small の絵が変わる）。
  - 重くなるのを受け入れ、実機で測る。

**M3（N7）通常の書き出しには、そもそも rd の窓口が無い**
- `fge-telemetry.js` は `--telemetry` を付けた書き出しの頁にしか入りません（`exportweb_page.go:50`・`exportweb_bundle.go:63`）。
- しかも `--telemetry` の書き出しは draft 扱いで、Service Worker を切り、wasm 側にも telemetry 用の部品（`WebLayer.devToolsTelemetry`）を入れる、と書き出し全体が変わります。
- したがって「`--demo-bridge` は要らない」は誤りです。`--with-live-editor` が窓口の JS と wasm 側の RemoteDebug を、draft にせずに束へ入れる経路を設計する必要があります。

**M4（m6）`labels` を `type` の中に置くと、エンジンの読み込みで弾かれる**
- `Schema.shapedType`（`Schema.flix:216`）は「type の object はキー 1 個」に限っているので、`{enum, labels}` はエラーになります。
- `FieldType.EnumT(List[String])` には labels を入れる場所が無く、`toJson` で書き戻すと消えます。
- `Schema.flix` の冒頭には「見せ方（widget）はエディタ専用で、エンジンは中身を開けない不透明な値として運ぶ」とあり、v3 の決め方はこの方針と逆です。
- **直し**: `widget: { "kind": "segmented", "labels": {...} }` のように widget に置きます。こうすればエンジンのパーサは直さずに済みます。代わりに `schema-form.ts:59` が widget を文字列しか受けていない所を直します。

**M5（N2・m2）エンジンはパスを持っているのに、送るのを id だけにして推測している**
- `DocTable.activeDocs` は既に「id → 表示中のパスの列」を返しています（`debug/active-docs.json` も同じ形）。
- id だけを送り、エディタ側で「`editableDocs` の先頭を選ぶ」と、`levels/*.json` のような glob の id では、実際に表示中の物とは別のファイルを開きます。
- **直し**: status 欄でパスも送ります（例 `activeDocs=id:path|path,id2:path`。空白を含むパスは encode する）。

**M6（N8）Phase 0 で巻き戻す範囲が足りない**
未コミットの差分にある、ゲーム専用の仮実装は表だけではありません。
- `fge-telemetry.js` の `due` が 1000ms から 180ms に変わっている（WhyNot の「毎コマ送らない」に反し、送る回数が約 5 倍になる）。
- `fge-web.js` に、`stickPlace.visible` があると画面の左半分どこでも触れる浮きスティックに変わる処理が入っている。全ゲームでこの欄の意味が変わります。
- `fgePadButtonAt` が `fge-pad-hidden` を見て判定から外している。

どれも巻き戻すか、Phase 3-2 の汎用の形に含めるかを明記します。`landscapeDesign` の差分は独立しているので残してかまいません。

## 3. MINOR

- **N1**:
  - 上限 1 だと元の強さで残す本数も 1 になり、候補の 1 位と 2 位が同点のとき、唯一の光の重みが 0 になって消えます。格子状に並べた光で起きやすい形です。
  - 「上限 1〜2 の時の安全処理」の中身を決めます（例: 上限 2 以下ではフェードしない）。
  - あわせて、上限を `Scene3dCmd` のどこに持つかと、DrawHash に含めるかを決めます。`droppedWarningsOf` の文言も今は `maxPointLights()` を表示するので、上限に合わせます。
- **N3**: `TestShaderDump` には ProgramKind を直に書いた所が 224 行以外にもあります（227 行の `windy` など）。`usages --receiver ProgramKind` で全部を洗い出します。
- **N4**:
  - 専用 uniform にするか、`fge_bumpStrength` の Param にするかが未決のままです。
  - `paramNameOk` が確かめるのは JSON を読む時だけで、Flix のコードで組んだ `Field.Param` は通りません。Param 案を採るなら、Spec の検証（`Issue`）で弾く必要があります。
- **N5**:
  - `bin/fge render` は `K=V` 形の引数なので（`FLIX_GE_PORTRAIT=1` と同じ流儀）、`--size-class` は形が合いません。
  - 切り替えるのは `ViewCtx#display` だけでは足りません。`World#isSmall` は update で `Frame#sizeClass` から作られるので、`Frame#sizeClass` も替えます。
- **N6**: `render_gl` は `PostStack`（engine_world）を知りません。「奥行きを読む後がけがある」ことを ScenePlan へどう渡すかを決めます（例: Scene3dCmd の旗）。奥行きの Pass も ScenePlan を通るので、メインの Pass と見分ける方法も決めます。
- **N7**: telemetry 有りの経路（`fge-telemetry.js:351`）は `ev.source !== window.parent` も見ていないので、origin の確認とあわせて足します。
- **N9**:
  - 再生位置は**今のコードで既に保たれます**。`sustainOps` が音量 0 の層も keep に入れて `setVolume(0)` するだけで、Web 側も gain を 0 にするだけです。
  - なので計画には「`withSustained` は直さない」と書くべきです。今の「`withSustained` 側でも〜」という書き方だと、直す物と読み違えます。
  - 注意点として、音量 0 の層も「鳴っている」と数えられ、`AudioMixer.markSustainedBusy` がそのバスの音を鳴っている扱いにし続けます。エンジン音のバスで BGM を下げる設定にしていると、BGM が下がったままになります。

## 4. 確認事項 2 の個別の答え

- **N1 の `max(1, limit - 2)`**: 範囲外の例外は起きません（上限 1 の同点だけ MINOR）。
- **N2 の `none`**: `renderStatusFields` は空の値を落とすので、欄を返す関数が自分で `"none"` を返せば成り立ちます。
- **N8 のスティックの true から false**: これで足ります。
- **N10 の `ok doc=<path> ms=<n>`**: 形はよいですが、返す時機が M1 のとおりです。

## 5. 判定

MAJOR が 6 件あるので **NO-GO** です。

着手順の提案:
1. Phase 0 を M6 まで含めた範囲で行う。
2. Phase 1-1 に着手する。
3. M5 を直してから 1-2。
4. N4 の uniform の渡し方を決めてから 1-3。
5. M2 を決め直してから 2-1。
6. M4 を直してから 2-3。
7. M3 と M1 を設計し直してから 3-1 と 3-3。
