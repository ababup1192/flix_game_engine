# `plans/engine-live-perf-extraction-plan.md` レビュー

計画の主張を 1 つずつ実コードと突き合わせました。計画の 11 項目のうち 3 項目は、既にエンジンかエディタにあるか、ほぼ要りません（3-1 のライト選び・2-3・5-2）。2-2 は前提が違います（今のハックはおそらく効いていません）。3-2 は既存の仕組みと重なり、3-3 は未コミットのコードに、シェーダーの本数が膨らむ欠陥があります。ハックが効いていない件だけは描き出しで確かめておらず、コードから推した結論です。

---

## [CRITICAL]

### C1. 3-1 ライトの優先度：もう実装されていて、提案のスコアにすると今より悪くなる
- **事実**: `Scene3d.Internal.PointLights.pickPointLights`（`engine/src/scene3d/Scene3d/Internal/PointLights.flix:26`）が既に次のことをしています。
  - ライトが上限を超えた時に、視錐台にどれだけ入っているか・画面の真ん中から何度ずれているかで点数を付ける。
  - `Sort.sortStableBy` で並べ、同点なら元の順を使う。
  - 選んだライトを元の順へ戻し、上限の境目にいるライトを `pointPickWeightOf` でなめらかに弱める。
- 計画の「先頭から機械的に切られる」は事実と違います。
- 提案のスコア `intensity*range²/dist²` は、`pointPickScoreOf` の WhyNot が退けた「目からの距離で選ぶ」方式です（見下ろしのカメラだと画面の下の端のライトばかり選ばれる）。境目でなめらかに弱める処理も無いので、ライトの入れ替わりで光が急に変わります。
- ゲームの `List.take(5)`（`DungeonMode.flix:709`）と `take(1..2)`（`RaceMode.flix:829`）は、上限の 8 本より少なく絞るための物です。つまり目的は軽くすることで、選び方の問題ではありません。
- **修正**: この項目は消します。要るのは「本数の上限をゲームか品質設定から下げる口」だけです。それは M2 にまとめます（上限を引数にして `pickPointLights`・`droppedLightsOf`・`Baked.slotsOf`・CPU 側まで通す）。

### C2. 3-1 fog.far でのカリング：視錐台を縮めるやり方は壊れ、絵も変わる
- `Scene3d.frustumOf` は描画だけの物ではありません。`pickPointLights`・`PointShadows.atlasFor`・`SoftRaster3d.renderLayer`・`InstanceValues`・`ScenePlan.groupScene`、それに bench まで共有しています（doc にも「GL と CPU が同じ物を使う」とある）。far を縮めると、影を落とす物・ライト選び・CPU の描き出しまで変わります。
- `LightModel3d.fogModel` は、目からの直線距離で霧の色へ 0〜1 で混ぜる線形の霧です。far より遠い物は消えるのではなく、霧の色で塗られます。背景の色・空・スカイボックスが霧の色と違えば、遠くの山などのシルエットは今は見えています。カリングするとそれが消え、絵が変わります。
- **修正**:
  - `frustumOf` は変えません。メインの Pass の不透明な物だけに使う、別の判定 `isBeyondFog` を作ります（球の中心までの距離 − 半径 > fog.far で判定。fog は直線距離なので平面の far では判定しない）。
  - 使う条件を「霧の色が背景と同じ」と決めます。影の Pass・ライト選び・SoftRaster3d は対象外です。
  - `Scene3d.unlit` の松明のビルボードなど、霧を通らない材質の扱いを確かめます。
  - `scene3dCounts` の数と reference 画像が動くので、絵の差の画素数を先に出し、人に止めて見せる段を入れます。

### C3. 2-2 は前提が違う：今のハックはおそらく効いていない。足りないのは配線だけ
- `PostParams` の `time` を使うのは `PostStack/Internal/Passes.flix:204`（画面の歪み）と `:308`（霧）だけです。カスタムパスの `Field.Time` は、描き手の時計の uTime を読みます。
- そのため `Main.flix:516` の `Clock.after(blurAmt, …)` はブラーに届かない見込みです。その場合、ブラーは遊んだ秒数に比例して強くなり続けます。**まず描き出しで、レース開始直後と長く遊んだ後を比べて確かめるべきです。** この項目は「ハックの置き換え」ではなく「バグ修正」で、回帰テストの期待値も変わります。
- `ShaderDoc.Field.Param` と `Render.withShaderParams`（`Render.flix:229`）は既にあります。足りないのは、骨組みに入ったカスタムパスの面（`bareOf` の `before` と `finishingOf` の `afterPasses`）へ、毎コマ数を付ける差し替えだけです。今ある `withMain` と同じ形で書けます。
- **修正**:
  - `ParamsRec` に Map を足すのは良い案です。ただし `ps_` で始まる名前は弾きます（`ReservedPassName` と同じく Issue を足す）。
  - 名前の決まりは `paramNameOk` に従わせます。
  - 名前は全カスタムパスで共有だと doc に書きます。
  - uParam の本数の上限を確かめます。

---

## [MAJOR]

### M1. 2-1 activeDocs：status は JSON ではない。既存の口で済む
- `/state?view=status` が返すのは JSON ではなく、`frame=… key=value` 形式の 1 行のテキストです（エディタの `bridge.ts:77-107` がそう読んでいる）。計画の「ステータスフレームの JSON に追加」には、追加する先がありません。
- **修正**: `App.withDocTable` の中で `App.addStatusField("activeDocs", w -> …)` を足すだけで済みます。RemoteDebug と WebLayer は変えません。
  - 出すのはパスではなく、editor 宣言の **id** を `,` でつないだ物にします。`DocTable.activeDocs` は id ごとにパスを束ねた形で、エディタの `editableDocs` も `id` を持っています（`main.ts:2763,2806`）。パスは空白や基準のずれで壊れます。
  - status は求められた時だけ組まれるので、fingerprint でのキャッシュは要りません（過剰設計）。むしろ今の `addOutput` は `keyOf` と `write` の両方で `activeDocs` を計算していて、毎コマ 2 回走っています（`App.flix:771-772`）。直すならこちらです。
  - キー名がゲームの欄とぶつかると上書きの警告が出ます。予約済みの名前として doc に書きます。
- **エディタ側**: 「選んでいる Doc が activeDocs に無ければ切り替える」を status のたびに判定すると、手で開いた見えていない Doc（レース中に rpg を直す、など）が次の確認で奪われます。今のコードは場面が変わった時だけ切り替えています（`main.ts:1999`）。
  - activeDocs の集合が変わった時だけ判定します。
  - `scrubbing`・`seekInFlight`・`sliderDragging`・`docInFlight` の間と、送っていない `pendingDocPatch` がある間は切り替えません。
  - これをしないと、タイムラインを巻き戻すたびに Doc が行ったり来たりします。

### M2. 3-2 RenderQuality：既存の仕組みと三重になり、決定論と変種の記録を壊す
- **既にある物**:
  - `PostStack.Quality {Auto, Low, Medium, High, Fixed}` と `resolveQuality(sizeClass)`（`PostStack.flix:92,483`）。
  - `Scene3d.directionalShadowFor(sizeClass)`（`Scene3d.flix:92`）。
  - 点光源の影の SizeClass ごとの予算（`TestPointShadows.testShadowBudgetsBySizeClass`）。
  - 端末の区分 `Display.SizeClass`。

  ここへ新しい `Tier` を足すと、品質の軸が 3 つになります。`Fixed` という名前も `PostStack.Quality.Fixed` と意味がぶつかります。
  **修正**: 新しい enum は作りません。`Display.SizeClass` から既存の `*For` 群を引く薄い入口にまとめるか、`PostStack.Quality` を広げます。
- **決定論**:
  - Auto の「GPU の能力やテレメトリで動的に切り替える」は入れません。`bin/fge render`・reference 画像・gl-parity がマシンごとに変わってしまいます。
  - サンプルは既に `isSmall` を World に入れています（`Main.flix:212`）。端末によって変わる値が World にあるので、別の端末でリプレイすると食い違う恐れがあります。移行で World から外し、view 側（`ctx#display#sizeClass`）だけで決めます。
  - 描き出しは SizeClass を固定し、引数で切り替えられるようにします。
- **shader-variants.json**:
  - 影の有無・PCSS・AO・点光源の影は、`ProgramKey.flix:33-47` の変種フラグです。
  - `web/shader-variants.json` は PC での `fge run`（Large）で記録されます。そのため Low でしか通らない変種が記録されず、WASM に入りません。
  - **修正**: 品質で変えるのは uniform で済む物（mapSize・PCF の半径・ライトの本数）だけにします。変種が変わる物を変えるなら、全区分を通して記録する手順を export の門に足します。
  - ライトの本数は、固定の上限 8 のループを本数で抜ける作りです（`testLightLoopBreaksOnTheCountInsideTheFixedBound`）。だから本数を下げても変種は増えません。
- **PostStack の骨組み**: `buildReusing` は、Stack が同じ参照かどうか（`isSameRef`）で前のコマの骨組みを使い回します。品質を当てるたびに Stack を作り直すと、毎コマ骨組みも作り直しになり遅くなります。作り直すのは SizeClass が変わった時だけにします。

### M3. 2-3 enum UI：もう対応済み。本当の問題は Doc の型
- エディタが読む schema は JSON Schema ではなく、エンジン独自の Doc schema（`sections`・`kind`・`type`）です。`type: {enum:[…]}` は既に読めて、`<select>` で出ます（`schema-form.ts:96-99`、`main.ts:1081`）。
- `oneOf`/`const` を持ち込むと、Studio と `/doc-design` の型名の一覧とずれます。
- 本当の問題は、`artLook` と `dungeonStyle` を int で持っていることです（`.claude/rules/flix.md` の「取りうる値が決まっている物は enum」に反する）。今のまま enum にすると値が `String(…)` で文字列になり、Doc の型が壊れます。
- **修正**:
  - Doc を文字列の enum（`"ruins"` など）に直し、Flix の読み込みで enum に変えます。
  - 表示名が要るなら、エンジンの schema 仕様に `labels` を足し、Studio とエディタの両方で読みます。
  - セグメントボタンは、今の select の見た目を変えるだけにします。

### M4. 3-3 withBumpField：未コミットのコードで、値ごとにシェーダーが増える
- `withBumpField` はまだ未コミットの変更（作業ツリーの 25 ファイル）です。
- `strength` がシェーダーの文字列に数字のまま焼き込まれています（ShaderGen の `") * " + f(bf#strength)`）。キャッシュの鍵 `SpecKey.hashMaterialWithBump` にも入っています。そのため strength の値ごとに別のプログラムになります。
- 影響: ライブエディタのスライダーで 1 回動かすだけで、何十回もコンパイルが走り、WebGPU のパイプラインも作られ、shader-variants.json も膨らみます。
- **修正**: strength は Param か uniform にします（`Field.Param` の WhyNot と同じ理由）。テストも「strength が違っても同じプログラムを使う」にします。`+bf` フラグで変種が倍になるので、shader-variants の記録をやり直す手順も計画に書きます。

### M5. 4-2 場面ごとの VirtualPad
- `fge-web.js`・`WebLayer.flix`・`exportweb_touch.go` は今、未コミットの変更中です（landscapeDesign）。同じファイルを触るので、作業の順番を決めておく必要があります。
- 切り替えた時は、`fgePadReleaseAll`（`fge-web.js:673`）のような全部離すやり方は使いません。**消えたボタンだけ**を離します。残ったボタンを押している指は残します。
- 検査 `checkPadPlaces`・`checkPadPlacesFit`、および「anchor と portraitDesign は一緒に書けない」制約は、presets の全部に当てます。
- ネイティブ・ヘッドレス・入力の台本の時は、この API は何もしないと明記します。

### M6. 4-1 `export-web --with-live-editor`
- 新しく作らずに、次の既存の物を使い回します。
  - `fge live` の editor dist.tar.gz の取得（コミット 977d81dd1）。
  - `go/live_unified.go:101` の `listEditableDocs`。
  - エディタ側の manifest の読み込み（`main.ts:2749-2770`）。
- `demo-manifest.schema.json` は、この実装の形から起こします。逆にしません。
- 公開 LP に置く WASM が、postMessage（`fge:demo-rd`）で `/doc` と `/scrub` を受け付けることになります。受け側で origin を確かめます。telemetry を勝手に有効にするのは別のフラグに分けます。manifest にプロトコルのバージョンも入れます。

### M7. 5-1 `crossfadeBank`
- `engine/src/core/AudioUtil.flix` から `App.Sustain`（engine_world）は参照できません。engine から engine_world は呼べない向きです。ただ Sustain はただの record の型なので、同じ形の record を返せば型は合います。そう明記します。
- `withSustained` の音は、リストから外れたコマで止まります。そのため、音量 0.015 未満で層を外すと、また入った時にループの頭から鳴り直します。外す・入れるに幅（ヒステリシス）を持たせるか、範囲内の層は音量 0 でも残します。
- 端の場合を決めます: 層が空・center が昇順でない・center が重なっている。
- 名前は Wwise の Blend Container など、業界の語に寄せます。
- エンジンの拡張にあたるので、事前の相談が要ります。

---

## [MINOR]
- **m1 5-2 は削除を推奨**: 今の deferred は 15 行で、すでにフォルダ単位の glob です。アセットごとに `group` を書く方が行数は増えます。自動で足す `export-web --apply-deferred` も既にあります。
- **m2 4-3 の警告バッジ**: `lastDocPatchMs` はフィールドごとではなく全体で 1 つで（`main.ts:482`）、別のスライダーに触ると 0 に戻ります。測っている時間には postMessage と再読み込みも入り、1200ms で打ち切られます。
  - フィールドごとの Map に持ちます。
  - エンジンの応答 `ok <ms>` で、再読み込みにかかった時間を返させます。
  - 閾値はスロットルの 25 と 120 にそろえます。
- **m3 6 章 プラグイン境界**:
  - 「エンジンに手を入れずに切り出せる」と書いていますが、RenderQuality と activeDocs は App に入ります。
  - ProceduralStone は CPU で生成する方式（`BakedSet`）です。境界に挙げた `ShaderDoc` で切り出すには、GPU へ移すのが前提になります。
- **m4 Phase の順番**: 2-3 は既に対応済みなので P0 から外し、ブラーのバグ（C3）を先にします。3-1 は fog カリングだけを残します。
- **m5 検証**:
  - 「各 Phase で make test」は「テストは絞って回し、全量はリリース前の 1 回」の規約とぶつかります。`make test-<name>` に絞ります。
  - 絵が変わる項目（C2・C3・M4）は、差の画素数を先に出し、人に止めて見せる段を入れます。
  - shader-variants の記録のやり直しと、WASM のサイズを測る手順も書きます。
- **m6 相談の記録**: engine の拡張は事前相談が規約ですが、計画に相談済みの印がありません。

---

## 進め方の提案
1. ブラーのバグ（C3）
2. activeDocs を `addStatusField` で出す（M1）
3. bump の strength を uniform へ移してからコミットする（M4）
4. 品質設定は SizeClass をまとめる入口として作る（M2）
5. fog カリングは「霧の色が背景と同じ」場合に限る（C2）
6. ライト選び（C1）と 5-2 は計画から外す

同じ内容を `~/.claude/plans/plans-engine-live-perf-extract-agile-feigenbaum-of-3ee4729f-a9fb-456f-8bdd-c39ca6f7c29c.md` にも書きました。
