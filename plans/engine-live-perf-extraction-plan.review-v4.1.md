# 判定: **GO**（CRITICAL 0・MAJOR 0・MINOR 5）

v4 で出た MAJOR-A・MAJOR-B は、どちらも v4.1 で塞がっていました。MINOR 1〜9 も反映されています。plan モードなので、このレビューは `~/.claude/plans/plans-engine-live-perf-extract-validated-acorn-…md` に書きました。

確かめ方: `bin/fge refactor` の索引と、git の未コミット差分と、Go と JS のソースを読んで突き合わせました。テストと描き出しは回していません。

## MAJOR の解消
- **A（Phase 1-3）**: `Render3d.Batch.batchKeyOf`（`Batch.flix:42`）の `BatchKey.Surface` には、法線マップの strength はありますが、bump の strength はありません。v4.1 はここへ bump の strength を足し、`R3dUniform.BumpStrength`（`uBumpStrength`）を `uNormalStrength` と同じ道で流す形にしています。実コードと合っています。
- **B（Phase 3-1）**: 次の 4 点が決まっていて、実コードと合っています。
  - `devToolsLiveDemo`（`due=false`・送信なし）
  - `telemetryEntryOf` と同じやり方での呼び先の書き換え
  - 専用の作業フォルダ
  - `liveDemoBridge` の旗
  
  `fge-telemetry.js:14-34` の既存の窓口は、コミット済みの部分にあることも確認しました（差分は 311 行より後だけ）。これを移す方針も妥当です。

## 残る MINOR（実装の途中で直せばよい）
1. **Phase 2-2 `allowFogCull` の既定値が決まっていない**: 計画は「false、または Color のみ有効」と書いていて、どちらにするか決まっていません。`depthItemOf` は場面を `Scene3d.scene` の `base` から作り直し、霧を持ちません。なので奥行き Pass は、旗が無くても霧の間引きから外れます。旗をやめるか、「既定 true・`Output.Color` のときだけ」に決めてください。旗をやめれば、事前相談の項目も 1 つ減ります。
2. **Phase 3-3 の seq は新しく作る物**: 今の `remoteDoc`（`RemoteDebug.flix:838`）が返すのは `ok doc=${path}` だけです。計画の「これまでどおり」という書き方は合っていません。seq は App が持つ連番にして、World にも scrub の履歴にも入れない、と書いてください。
3. **Phase 1-3 は GL と WebGPU で値の流し方が違う**:
   - GL は `Material.bindNormalMap` の中の `put1f` で渡しています。これは法線マップを当てる時しか走らないので、`uBumpStrength` には別の bind の分岐が要ります。
   - WebGPU は `MaterialValues.put` の draw 値で渡します。draw 値の **6・7 番は空き**でした（使われているのは 0〜5・8〜11・12〜・20〜・28〜29）。
4. **Phase 2-1 の `maxPointLights` 欄が落ちる所がありうる**: `depthItemOf` のように、`Scene3d.scene` の `base` へ欄を写して場面を作り直す所では、この欄が既定値へ戻ります。奥行き Pass は光を使わないので問題ありません。光を使う Pass に同じ作りの所が無いか、`usages` で確かめてください。
5. **Phase 1-2 のパーセントエンコード**: パスだけでなく id も対象に入れてください。glob の id には `:` や `,` が入りえます。

Phase 0 から計画どおり着手して問題ありません。ただし事前相談の 9 項目は、それぞれの Phase に入る前に合意を取る必要があります。
