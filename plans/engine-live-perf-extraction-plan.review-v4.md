# v4 最終レビュー：**NO-GO**（CRITICAL 0・MAJOR 2・MINOR 9）

MAJOR が 2 件残っているので NO-GO です。ただし、どちらも計画に数行足せば塞がり、設計を組み直す必要はありません。Phase 0・1-1・1-2・2-1・2-3 は v4 のまま着手してかまいません。

確かめ方: `bin/fge refactor` の索引と、git の未コミット差分と、エディタ側の `bridge.ts` を読んで突き合わせました。テストと描き出しは回していません。plan モードのため、レビューは `~/.claude/plans/plans-engine-live-perf-extract-moonlit-gray-…md` に書きました（`plans/…review-v4.md` は空のままです）。

## 1. v3 の指摘が塞がったか

| 指摘 | 状態 |
|---|---|
| M1・M2・M4・M5・M6 | 塞がった |
| N1・N3・N4・N7・N9 | 塞がった |
| M3 | JS 側だけ塞がった。wasm 側が残る（MAJOR-B） |
| N5・N6 | 方針は塞がったが、細かい所が実コードと合わない（MINOR 2・3） |

## 2. MAJOR

**MAJOR-A（Phase 1-3）strength をハッシュから外すと、batch の鍵からも消える**
- `Render3d.Batch.batchKeyOf`（`render_gl/src/Render3d/Batch.flix:42`）の `BatchKey.Surface` が持つのは、`shaderHash`・`m#params`・法線マップの `strength`・wind・clearcoat です。bump の strength はありません。
- v4 のとおり `hashMaterialWithBump` から strength を外すと、strength だけが違う 2 つの材質が 1 つの instanced draw にまとまり、先頭の物の値で描かれます。描き出しの差分で初めて気づく種類の絵の間違いです。
- **直し**:
  - `BatchKey` に bump の strength を足す。
  - 法線マップの strength と同じ道で値を流す。変更するファイルに `Uniforms.flix`（`R3dUniform` に `BumpStrength`）・`MaterialValues.put`（draw 値のスロット）・GL の bind・WGSL の struct を加える。
  - 名前は既にある `uNormalStrength` に合わせて **`uBumpStrength`** にする（`u_bumpStrength` は命名の流儀から外れる）。

**MAJOR-B（Phase 3-1）書き出した wasm に RemoteDebug を入れる手順が書かれていない**
- `WebLayer.flix:6` の WhyNot に「配る版は RemoteDebug を持たない」とあります。
- `--telemetry` は、`go/exportweb_telemetry.go` の `telemetryEntryOf` で WebMain の呼び先を `devToolsTelemetry` に書き換え、別の作業フォルダ（`exportweb_paths.go:108`）で組んでいます。
- v4 は「WebLayer の最小 RemoteDebug 窓口」としか書いておらず、配る版にどう入れるかが決まっていません。次を決めてください。
  - DevTools の新しい組（`due=false`・送信なし）
  - WebMain の呼び先の書き換え
  - 作業フォルダの分け方
  - manifest の旗と、web-check での扱い
  - `/doc`・`/scrub`・`/state` だけを通す絞り込みを置く場所（JS の `validRd` か Flix か）
- この組を足すことは、事前相談の一覧にも入れてください。
- また、コミット済みの `fge-telemetry.js` の冒頭 14〜34 行に、iframe の中で鍵なしで開く窓口が**既にあります**（`ev.source` と origin の確認も済み）。`fge-live-bridge.js` を新しく書くのではなく、この部分を移してください。同じ物を 2 つ持たないためです。

## 3. 新しい仕様と実コードの突き合わせ（MINOR）

1. **テストのコマンド名**: `make test-poststack`・`test-sceneplan`・`test-doctable`・`test-remotedebug`・`test-shader`・`test-scene3d` はどれもありません。`test-%` はパッケージのフォルダ名を取るので、`test-engine`・`test-engine_world`・`test-render_gl` に直します。
2. **SIZE_CLASS**: `bin/fge` の `K=V` は環境変数 K をそのまま置きます。`SIZE_CLASS=small` と書いても `FLIX_GE_SIZE_CLASS` にはならないので、どちらか一方の名前に揃えます。
3. **allowFogCull**:
   - PostStack が読む奥行きは、`depthItemOf`（`Passes.flix:465`）で作った別の `Output.Depth` の場面です。色の Pass で間引いても、奥行きを読む後がけには響きません。旗を置く理由を書き直してください。
   - あわせて、PostStack が無い時の既定値・誰が旗を立てるか（`Passes` が items を回す所が自然）・DrawHash に含めるかを決めます。
4. **`withPostStackParamsFor`**: Stack の参照を持っておくのはゲームの側で、エンジンは覚えません（今のサンプルの `racePost`・`raceMobile` と同じ形）。そう書いておきます。
5. **docCost**:
   - 1 コマに patch が複数来ると、最後の seq の分しか届きません。一時停止中は届きません。
   - コマの時間は World から作る status 欄では取れないので、App の中で測って出す欄にします。
   - `bridge.ts` の `patchDoc` は bool を返すので、seq と ms を受け取るには直す必要があります。変更するファイルに加えます。
   - `ok doc=… seq= ms=` の形そのものは、今の `startsWith("ok")` の判定とぶつからないので問題ありません。
6. **N1**: 上限 2 以下でフェードを止めると、順位が入れ替わった瞬間に光がパッと切り替わります。これを受け入れることを明記します。
7. **事前相談の一覧**に足すもの: `allowFogCull`（Scene3dCmd の欄）・status の `activeDocs` 欄・`--with-live-editor` の wasm の組。
8. **番号の食い違い**: 節の番号（2-1 など）と Phase の番号（1-1 など）がずれていて読みにくいです。
9. **draw 値のスロット**: `MaterialValues` の draw 値で空いているスロットを確かめます（6・7 番が空いていそうですが、未確認です）。

## 4. 判定

MAJOR が 2 件あるので **NO-GO** です。A と B を直して v4.1 にすれば、その時点で GO と考えます。MINOR は実装の途中で直してもかまいません。
