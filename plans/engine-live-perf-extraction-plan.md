# エンジン・ライブエディタ機能抽出＆パフォーマンス基盤 実装計画（v4.1）

- 対象リポジトリ:
  - `flix_game_engine`（`engine` / `engine_world` / `render_gl` / `engine_web` / `go` / `examples/unified-live-rpg`）
  - `flix-game-live-editor`（`editor/src/`）
- 前提・規約:
  - サンプルゲーム `examples/unified-live-rpg` でゲーム側が自前実装・ワークアラウンドしている **ライブエディタ連携** および **パフォーマンス最適化** を、エンジン本体とライブエディタへ引き上げる。
  - **プラグイン化（プロシージャル材質・3D ダンジョン・車両物理等）は本計画のスコープ外**とし、本計画完了後に切り出せる拡張境界だけを意識する。
  - **エンジン拡張の事前相談対象（実装着手前にユーザー合意を得る項目）**:
    - `PostStack.withParamsFloat` / `PostStack.withParamsFloats`
    - `App.addStatusField` の予約済み `activeDocs` 欄（および `docCost` 欄）
    - `Scene3d.withBumpField`（`uBumpStrength` 化含む）
    - `App.withPostStackParamsFor`（`SizeClass` 渡し）
    - `Scene3d.withMaxPointLights` / `Scene3d.pointLightBudgetFor`
    - `export-web --with-live-editor` 用の非 draft WASM DevTools 組（`devToolsLiveDemo` 等）
    - `App.withTouchPreset`
    - `engine_world` の `AudioBlend`（多段音声ブレンド）
  - **テスト方針**: 各 Phase の検証はパッケージ単位の `make test-engine`・`make test-engine_world`・`make test-render_gl` に絞り、全量 `make test` はリリース前ゲートで 1 回だけ回す。
  - **絵が変わる項目の扱い**: Phase 1-1（ブラー修正）・Phase 1-3（bump uniform 化確認）・Phase 2-1（ライト予算）・Phase 2-2（fog カリング）は必ず **GL / WebGPU の描き出し** で差分画素数を出し、人に止めて見せて承認を得てから基準画像を更新する。

---

## 全体スコープとフェーズ構成

| Phase | 対象 | 項目 | 絵が変わるか |
| :---: | :--- | :--- | :---: |
| **Phase 0** | Engine | `ProgramKind` 全箇所の型修復 ＆ `fge-telemetry.js` / `fge-web.js` の仮実装全面巻き戻し | No |
| **Phase 1-1 (P0)** | Engine | `PostStack.PostParams` カスタム Uniform 配線（`withParamsFloat`）＆レースブラー不具合修正 | **Yes** |
| **Phase 1-2 (P0)** | Engine + Editor | `DocTable.withActiveWhen` → `status` の `activeDocs=id:path|path` 配信＆エディタ自動切替 | No |
| **Phase 1-3 (P0)** | Engine | 未コミット `Scene3d.withBumpField` の `uBumpStrength` uniform 化＋`BatchKey` 追加＆本流化 | **Yes（一致確認）** |
| **Phase 2-1 (P1)** | Engine | `App.withPostStackParamsFor`（SizeClass 渡し）＆`Scene3d.withMaxPointLights`＆`World#isSmall` 除去 | **Yes** |
| **Phase 2-2 (P1)** | Engine | メイン Pass 不透明物専用の `fog.far` 遠距離カリング（`isBeyondFog`） | **Yes** |
| **Phase 2-3 (P1)** | Engine + Editor | Doc の `artLook` / `dungeonStyle` 文字列 enum 化 ＋ `widget` 内 `labels` 対応＆セグメント UI | No |
| **Phase 3-1 (P1)** | Engine + Editor | `fge export-web --with-live-editor`（非 draft WASM RemoteDebug 組＋既存 iframe 窓口移設）＆ telemetry origin/`ev.source` 修正 | No |
| **Phase 3-2 (P1)** | Engine | 場面別 `VirtualPad` プリセット切替（`App.withTouchPreset`、消えたボタンのみ key-up） | No |
| **Phase 3-3 (P1)** | Engine + Editor | パッチ適用コスト計測（即時 `ok doc=<path> seq=<n> ms=<applyMs>` ＋ App 計測 `docCost=<seq>:<ms>`）＆警告バッジ | No |
| **Phase 4-1 (P2)** | Engine (`engine_world`) | 連続パラメータ駆動の多段音声ブレンド（`AudioBlend`・全層出力＆音量 0 維持） | No |

---

## Phase 0（着手の前提・作業ツリーの修復）

他の Phase に入る前に、作業ツリーに混在している既存の問題を先に解消する:
1. **型検査の赤を修復（`render_gl/test/TestShaderDump.flix` ほか）**:
   - `bin/fge refactor usages --receiver ProgramKind` で `ProgramKind` を直接構築している全箇所（`TestShaderDump.flix:224`、`:227` の `windy` 等）を洗い出して `bumpField` 欄を補完し、`make test-render_gl` および `bin/fge refactor` の型付き索引が通る状態へ戻す。
2. **エンジン JS のゲーム専用仮実装を全面的に巻き戻す**:
   - `engine_web/js/fge-telemetry.js`: ゲーム専用のモード名＆日本語ボタンラベル直書きテーブル **および `due` の `1000ms -> 180ms` 短縮変更** を巻き戻す。
   - `engine_web/js/fge-web.js`: `stickPlace.visible` で画面左半分全体を浮きスティック化する仮処理、および `fgePadButtonAt` の `fge-pad-hidden` 判定を巻き戻す（これらは Phase 3-2 の汎用プリセット仕様として明示設計で入れ直す）。
   - ※ `landscapeDesign` 関連の差分は独立しているため残す。

---

## Phase 1（P0）詳細設計

### Phase 1-1. `PostStack.PostParams` カスタム Uniform 配線＆ブラー不具合修正（Engine）
- **前提確認（最優先ステップ）**:
  - `PostStack/Internal/Passes.flix:204,308` は `PostParams#time` を画面歪み・霧にのみ渡しており、カスタムパスの `ShaderDoc.Field.Time` は描き手の時計の `uTime` を読む。
  - 実装前に `bin/fge render` で「レース開始直後」と「長時間経過後」を比較し、`Main.flix:516` のブラーが経過時間で壊れていることを実測確認する。
- **変更内容**:
  - `engine_world/src/PostStack.flix`:
    - `ParamsRec` に `floats = Map[String, Float64]` を追加（`noParams()` は `Map.empty()`）。
    - `pub def withParamsFloat(name: String, value: Float64, p: PostParams): PostParams` / `withParamsFloats(m: Map[String, Float64], p: PostParams): PostParams` を追加。
    - `ps_` プレフィックスは PostStack 予約領域として弾き、`ReservedPassName` と同等の `Issue`（`ReservedParamName`）を返す。名前は既存の `paramNameOk` に従わせる。
    - `floats` の名前空間は全カスタムパスで共有される旨を doc コメントに明記する（`Map` 件数での uParam 上限検査は行わない）。
  - `engine_world/src/PostStack/Internal/Passes.flix`:
    - `buildReusing` の `bareOf`（`before`）および `finishingOf`（`afterPasses`）に保持されているカスタムパス面に対し、既存の `withMain` と同じ仕組みで毎コマ `Render.withShaderParams(floats, ...)` を差し込む（`Skeleton` 参照同一性キャッシュを壊さない）。
  - **サンプル修正 (`examples/unified-live-rpg/src/Main.flix`)**:
    - `radialMotionBlurPass()` の `Field.Time` を `Field.Param({ name = "blurAmount" })` に変更し、`racePostParams` で `PostStack.withParamsFloat("blurAmount", blurAmt)` を渡す。
- **検証**:
  - `make test-engine_world`（骨組み再利用維持・`ps_` 予約検出・`paramNameOk`・未指定時 0.0 フォールバック）。
  - レース場面の GL/WebGPU 描き出しで差分画素数を出し、ユーザー承認後に基準画像を更新。

### Phase 1-2. `DocTable.withActiveWhen` → `status` の `activeDocs` 配信＆エディタ自動切替（Engine + Editor）
- **現状の正確なデータフロー**:
  - `/state?view=status` は `frame=… key=value` 形式の 1 行テキスト（エディタ `editor/src/model.ts:213` の `parseStatusLine` がパース）。
  - `App.renderStatusFields`（`engine_world/src/App.flix:518`）は空文字のフィールドを出力しない。
  - `addOutput` の `write` は `keyOf` が変わった時のみ呼ばれるため、既存の `App.flix:771-772` は無改造。
- **変更内容**:
  - **Engine (`engine_world/src/App.flix`)**:
    - `RemoteDebug`・`WebLayer` は無改造のまま、`App.withDocTable` 内で `App.addStatusField("activeDocs", w -> ...)` を登録する。
    - **出力形式**: `DocTable.activeDocs(rows, world)` の `(id, paths)` を **id と実表示パスの両方を欠落させずに** 出力する:
      - 形式: `activeDocs=id1:pathA|pathB,id2:pathC`（`id` とパスの両方で空白・`,`・`:`・`|`・`%` をパーセントエンコード）。
      - 表示中 Doc が 0 件のときは `"none"`（`activeDocs=none`）を出力する（`novel=none` と同規約。これにより「表示中 0 件」と「未対応の古いエンジン」を区別できる）。
    - `"activeDocs"` を `App.addStatusField` の予約済みキー名として doc に明記する。
  - **Editor (`flix-game-live-editor/editor/src/model.ts`, `editor/src/main.ts`)**:
    - `model.ts:213` の `parseStatusLine` で `activeDocs` をパースし、`LiveStatus.activeDocs?: Array<{ id: string; paths: string[] }>` へ格納:
      - キー欠落 → `undefined`（古いエンジン → 従来の `matchDocForScene` へフォールバック）
      - `activeDocs=none` → `[]`（表示中なし → 切替しない）
      - `activeDocs=id:path|...` → デコードして `{ id, paths }` 配列に展開
    - **自動切替の発火条件と解決規則**:
      - 表示中パスの集合キー（ソート済み `id:paths` 文字列）が `lastAppliedActiveDocsKey` から変化した時だけ切替対象にする（同一場面で手動選択した別 Doc を奪わない）。
      - `scrubbing || seekInFlight || sliderDragging || docInFlight || pendingDocPatch !== null` の間は切替を抑止し、`lastAppliedActiveDocsKey` を更新せず保留する。抑止解除後の次の status 更新で集合が変わったままなら 1 回だけ切り替える。
      - 切替先のパスはエンジンが送った **実表示パス `paths`** と `editableDocs` を照合して決定する（現在選択中パスがいずれかの表示中 `paths` に含まれていれば維持、そうでなければ先頭の表示中パスを開く）。
- **検証**:
  - Engine: `make test-engine_world` で `activeDocs=id:path|path`・パーセントエンコード・`activeDocs=none`・予約キー衝突警告をテスト。
  - Editor: `vitest` で `parseStatusLine`（`none` / 複数パス / エンコード / 欠落）、集合変化時切替、手動タブ維持、抑止中の保留→解除後反映、glob id での正確な実パス選択をテスト。

### Phase 1-3. 未コミット `Scene3d.withBumpField` の `uBumpStrength` uniform 化＋`BatchKey` 追加＆本流化（Engine）
- **現状の欠陥**:
  - `bf#strength` がシェーダーソース文字列に直書きされ `SpecKey.hashMaterialWithBump` にも含まれているため、スライダー操作でシェーダー／パイプラインが爆発する。
  - また、単にハッシュから外すだけだと `Render3d.Batch.batchKeyOf`（`Batch.flix:42`）の `BatchKey.Surface` に bump strength が無いため、strength だけ異なる 2 つの材質が 1 つの instanced draw にまとまり先頭の値で上書き描画されてしまう。
- **変更内容（既存の `uNormalStrength` と完全に同じ経路で流す）**:
  - `render_gl/src/Render3d/Uniforms.flix`: `R3dUniform.BumpStrength` を追加し、名前は `uNormalStrength` に揃えて **`uBumpStrength`**（`float` / `Ty.F32`）とする。
  - `render_gl/src/Render3d/Batch.flix`: `BatchKey.Surface` に bump の `strength` を追加し、strength が異なる材質が誤って同一 instanced draw に束ねられるのを防ぐ。
  - `render_gl/src/Render3d/MaterialValues.flix`: WebGPU 側は `draw` 値配列の空きスロット（実確認済み: 6・7 番が空き）に `BumpStrength` を割り当てて `MaterialValues.put` で書き込み、WGSL の material uniform struct へ配線する。
  - GL 側は `Material.bindNormalMap`（法線マップ時のみ実行）とは独立した `uBumpStrength` 用の `put1f` bind 分岐を追加する。
  - `ShaderGen.flix` / `ShaderGen/Wgsl.flix` / `Render3dShaders.flix`: `bumpHeight` の法線摂動係数に `uBumpStrength` を使う。
  - `SpecKey.hashMaterialWithBump`: `strength` の値をハッシュ対象から外し、`height` の AST 構造と `bumpField` 有無のみをハッシュ対象にする（`strength` が異なっても同一プログラム・同一パイプラインを共有）。
  - `DrawHash.flix`: 描画ハッシュには `strength` を残す。
  - `docs/scene3d.md`: `Scene3d.withBumpField` の使い方と「連続 UV 推奨（量子化 UV での `dpdx`/`dpdy` スパイク回避）」を追記。
- **検証**:
  - `make test-engine` / `make test-render_gl`: 「`strength` が異なっても同一プログラム鍵・同一 WGSL/GLSL ソース」「`strength` が異なる 2 材質が別 `BatchKey` に分かれること」「WGSL/GLSL 両コード生成検証」。
  - **描画検証**: `SoftRaster3d` は `bumpField` を読まないため、必ず **GL / WebGPU（`bin/fge render` GPU 経路）** で変更前後の差分画素数を比較し一致を確認。
  - `+bf` 変種追加に伴い `web/shader-variants.json` を再記録し、シェーダー本数と `export-web` の WASM サイズ変化を記録。

---

## Phase 2（P1）詳細設計

### Phase 2-1. `App.withPostStackParamsFor` ＆ `Scene3d.withMaxPointLights` ＆ `World#isSmall` 除去（Engine）
- **設計方針**:
  - 既存の `Display.SizeClass`・`PostStack.Quality`・`Scene3d.directionalShadowFor(sizeClass)`・点光源影予算を活かし、**新しい `Tier` enum は作らない**。
  - 決定論厳守のため GPU 能力／テレメトリによる動的切替は入れず、`Display.SizeClass` のみから決める。
- **変更内容**:
  1. **点光源上限の動的指定（`Scene3d` / `PointLights.flix`）**:
     - `Scene3d.Scene3dCmd`（または `Scene3d` 内部フィールド）に `maxPointLights = Option[Int32]`（`None` は既定の `Scene3d.maxPointLights()` = 8）を追加し、`DrawHash.flix` にも含める（実装時に `bin/fge refactor usages Scene3d.scene` で光を使う Pass 側で欄が落ちないかも確認する）。
     - `Scene3d.pointLightBudgetFor(sizeClass: Display.SizeClass): Int32`（`Small -> 2`, `Medium -> 4`, `Large -> 8`）と `Scene3d.withMaxPointLights(limit: Int32, scene: Scene3dCmd)`（`1..Scene3d.maxPointLights()` にクランプ）を追加。
     - **CRITICAL 修正 (`PointLights.flix:77`)**:
       - 上限 `limit <= 2` のときは **境界フェードを行わず重み `1.0` 固定** とする（上限 1 で 1 位・2 位同点時に唯一のライトの重みが 0 になって消える不具合を防止。なお上限 2 以下では順位入替時に光がパッと切り替わる挙動を受け入れることを仕様として明記する）。
       - 上限 `limit >= 3` のときは `fullRanks = Int32.max(1, limit - 2)` で動的に `scores` を参照する。
     - 上限引数を通すのは **`pickPointLights` と `droppedLightsOf` のみ** とし、`droppedWarningsOf` の警告文言も固定の `maxPointLights()` ではなく実効上限 `limit` を表示する。`Baked.slotsOf`・`Uniforms`・`UniformLayout`・`SoftRaster3d` の `maxPointLights()` は配列サイズ定義なので **8 のまま残す**（シェーダー変種は増えない）。
  2. **`World#isSmall` を外すための PostStack 入口（要事前相談）**:
     - `App.withPostStackParamsFor(sizeClass -> World -> PostStack.Stack, World -> PostStack.PostParams)` を追加する。
     - 各 `SizeClass` の Stack 参照（例: `racePost` / `raceMobile`）を事前構築して持ち回るのは **ゲーム側の責務**（エンジン側では覚えない。既存 `Main.flix` と同じ形）とし、`buildReusing` の `isSameRef` 骨組みキャッシュを維持する。
     - サンプルの `Main.flix:212` から `World#isSmall` を完全削除する。
  3. **ヘッドレスでの `SizeClass` 切替（既存 `K=V` 流儀に統一）**:
     - `bin/fge` の `K=V` 引数は環境変数 `K` をそのまま設定する仕組みなので、変数名を **`FLIX_GE_SIZE_CLASS=small|medium|large`**（既定 `large`、`FLIX_GE_PORTRAIT=1` と同一命名流儀）に統一する。
     - 切替対象は `ViewCtx#display#sizeClass` と **`Frame#sizeClass` の両方** とする。
- **検証**:
  - `make test-engine` / `make test-render_gl`: 「`limit ∈ {1, 2, 4}` × 候補 `limit+1..8` × 格子状同点ケース」で範囲外例外・光消滅が起きないことをテスト。
  - `FLIX_GE_SIZE_CLASS=small` / `large` で GL/WebGPU 描き出し差分を確認。

### Phase 2-2. メイン Pass 不透明物専用の `fog.far` 遠距離カリング（Engine）
- **変更内容 (`render_gl/src/Render3d/ScenePlan.flix`)**:
  - 既存の `Scene3d.frustumOf` は一切変更しない。
  - **奥行き Pass との分離（新規フラグ不要）**:
    - `PostStack` の `depthItemOf`（`Passes.flix:465`）は `Scene3d.scene` の `base` から霧を持たない `Output.Depth` 場面を作り直すため、`Scene3dCmd` に新規フラグを増やさずとも、`ScenePlan` 内で **`Output.Color` メイン Pass のみ有効** とするだけで奥行き Pass・影 Pass・ライト選び・`SoftRaster3d` は確実に除外される。
  - メイン Pass の不透明物専用の判定 `isBeyondFog(camEye, fogFar, sphere)`（`dist(camEye, center) - (radius + dispMargin) > fogFar`）を追加:
    - 適用条件: メイン Pass（`Output.Color`）∧ 不透明物 ∧ `fog = Some(f)` ∧ `background = Some(bg)` ∧ **霧色 == 背景色** ∧ スカイボックス／空表現無し。
    - `withWind` / `withWaves` で頂点が動くインスタンスは、最大変位量 `dispMargin` を外接球半径へ加算（または対象外）。
    - 実装前に `LightModel3d` / `Render3dShaders.flix` で `emission` が霧の後に足されないか、`Scene3d.unlit` が霧を通るかを確認し、霧を突き抜ける材質は対象外にする。
- **検証**:
  - `make test-render_gl` で全条件（霧色一致/不一致・`Output.Depth` Pass・影 Pass・風揺れ・unlit/発光）をテスト。
  - GL と CPU（`SoftRaster3d`）で `scene3dCounts` がずれるテスト・`gl-parity`・reference 画像の差分画素数を確認し、人に止めて見せて承認を取る。

### Phase 2-3. Doc の `enum` 型化＋`widget` 内 `labels` 対応＆セグメント UI（Engine + Editor）
- **現状の正確な仕様（`Schema.flix` 準拠）**:
  - `Schema.shapedType`（`Schema.flix:216`）は「`type` の object はキー 1 個」に限っており、`widget` は「エディタ専用の不透明な値としてエンジンがそのまま運ぶ」設計。
- **変更内容**:
  - **エンジンパーサは無改造** とし、表示ラベルとセグメント指定は `widget` 側へ置く:
    ```json
    "type": { "enum": ["crisp_pbr", "retro_ps1", "painterly"] },
    "widget": { "kind": "segmented", "labels": { "crisp_pbr": "くっきりPBR", "retro_ps1": "レトロPS1", "painterly": "ペイント調" } }
    ```
  - **サンプル Doc (`examples/unified-live-rpg/assets/dungeon3d.game.json`, `dungeon3d.game.schema.json`, `Docs.flix`)**:
    - `artLook` を `"crisp_pbr" | "retro_ps1" | "painterly"`、`dungeonStyle` をラベルと一致する `"ruins" | "brick" | "temple" | "ice_cavern" | "lava_fortress"` の文字列 enum へ変更し、Flix 側も `enum ArtLook` / `enum DungeonStyle` として読み込む。
  - **Editor (`flix-game-live-editor/editor/src/schema-form.ts:59`)**:
    - `widget` を文字列（既存互換）とオブジェクト（`{ kind?: string, labels?: Record<string, string> }`）の両方で受け取れるように拡張。
    - `type: { enum: [...] }` で `widget.kind === "segmented"`（または選択肢 2〜4 個）のときセグメントボタン描画、それ以外は `<select>` 描画（表示名は `widget.labels?.[v] ?? v`、送信値は文字列 enum のまま）。
- **検証**:
  - Engine: `make check` ＋ `dungeon3d` 読み込みテスト・GPU 描画一致確認。
  - Editor: `vitest` で `widget` 文字列互換・オブジェクト `labels` 解決・セグメント UI 描画・パッチ送信をテスト。

---

## Phase 3（P1）詳細設計

### Phase 3-1. `fge export-web --with-live-editor`（非 draft WASM 組み込み）＆ origin/`ev.source` 検証修正（Engine CLI + Editor）
- **現状の正確な構造**:
  - `WebLayer.flix:6` の方針どおり、通常配布ビルドは RemoteDebug を持たない。
  - `--telemetry` は `go/exportweb_telemetry.go` の `telemetryEntryOf` で WebMain の呼び先を `devToolsTelemetry` へ書き換え、別作業フォルダ（`exportweb_paths.go:108`）で組み、draft 扱い＆Service Worker 無効化になる。
  - また、コミット済みの `engine_web/js/fge-telemetry.js:14-34` に、iframe 内で鍵なし・`ev.source` & 同一 `origin` 確認済みの rd 窓口が既に存在する。
- **変更内容（WASM 側・JS 側・CLI 側の具体設計・要事前相談）**:
  1. **WASM 側の新しい DevTools 組 (`engine_web/src/WebLayer.flix`)**:
     - `devToolsLiveDemo`（仮称）を追加: RemoteDebug 窓口は有効にするが、telemetry の定期送信（`due` / HTTP POST）は一切持たない（`due = false`・送信なし）。
     - 受け付けるコマンドは **Flix 側（または共通 `validRd` 層）で `/doc`・`/scrub`・`/state` のみに絞り込む**（ファイル書き出しや任意デバッグコマンドを遮断）。
  2. **Go 側の書き換え・作業フォルダ・`web-check` (`go/exportweb_*.go`)**:
     - `go/exportweb_telemetry.go` の `telemetryEntryOf` と同じ仕組みで、`--with-live-editor` 時は WebMain の呼び先を `devToolsLiveDemo` へ書き換える。
     - 作業フォルダは `--telemetry` とは独立した専用ディレクトリ（例: `web-live-demo-export`）に分離してビルドキャッシュ衝突を防ぐ。
     - 出力は **非 draft**（公開 LP で `web-check` を通過可能）とし、`bundle.json` / `demo-manifest.json` に `liveDemoBridge: true` かつ `protocolVersion: 1` を明記、`web-check` が「公開用 Live Editor デモ」として正当に検証できるようにする。
  3. **JS 側の重複排除＆既存セキュリティ穴の修正**:
     - 新規に重複実装を書かず、**`fge-telemetry.js:14-34` の既存 iframe rd 窓口（`ev.source === window.parent`・同一 `origin` 確認済み）を独立ファイル `fge-live-bridge.js` へ切り出し**、`--with-live-editor` の頁にはそれだけを載せる（`--telemetry` の頁からも共有して重複ゼロにする）。
     - `fge-telemetry.js:351-364`（telemetry 有り経路）にも `ev.source === window.parent` および `ev.origin === window.location.origin` 検証を追加し、返信先の `"*"` を `ev.origin` へ修正する。
  4. **既存資産の再利用**:
     - エディタ静的アセット取得は `fge live` の `dist.tar.gz` 取得（コミット `977d81dd1`）を、編集対象 Doc 一覧は `go/live_unified.go:101` の `listEditableDocs` を再利用。
     - `demo-manifest.schema.json` は既存の `main.ts:2749-2770` から起こし、LP 二重配置防止の `--game-url ../../play/<slug>/index.html` を用意。

### Phase 3-2. 場面別 `VirtualPad` プリセット切替（Engine）
- **前提**: Phase 0 で `fge-telemetry.js` / `fge-web.js` の仮実装を巻き戻し、`landscapeDesign` の差分を整理してから着手する。
- **変更内容**:
  - `project.json` の `web.virtualPad` に任意 `presets: { [name: string]: VirtualPadConfig }` を追加（既存の単一定義と 100% 後方互換）。
  - 表現力:
    - プリセットごとに **同じ `action` で `label` だけ差し替え可能**。
    - プリセットごとに **スティックの有無（`stick: true | false`）と浮きスティック指定（明示オプション `floatingStick: true`）** を切替可能にし、`stick: true -> false` 切替時はスティック軸を `(0, 0)` に戻してタッチ追跡を解放する。
  - `go/exportweb_touch.go`: 既存の `checkPadPlaces`・`checkPadPlacesFit`・「`anchor` と `portraitDesign` の排他制約」・ボタン上限 4 個を **`presets` の全エントリへ適用**。
  - `App.withTouchPreset(w -> String)`: ネイティブ・ヘッドレス・入力台本リプレイ時は **完全に no-op** とし、決定論に一切影響させない。
  - `fge-web.js`: プリセット切替時は `fgePadReleaseAll` を使わず、**消えたボタンのキーコードだけを key-up** する（残るボタンの押しっぱなしを維持）。

### Phase 3-3. パッチ適用コスト計測（即時応答＋App 計測 `docCost`）＆警告バッジ（Engine + Editor）
- **一時停止中ハング＆1200ms タイムアウトの回避設計**:
  - `RemoteDebug.remoteDoc`（`App/RemoteDebug.flix:838`）はこれまでどおりその場で即時応答しつつ、応答形式を `ok doc=<path>` から **`ok doc=<path> seq=<seq> ms=<applyDocMs>`** へ拡張する（`seq` は `App` 内部の非決定論連番とし、`World` にも scrub 履歴にも入れない。既存の `startsWith("ok")` 判定と後方互換、一時停止中も 1200ms タイムアウトしない）。
  - 次の 1 コマの `updateMs + buildMs` は `World` ではなく **`App` ループ内部で計測** し、App 組み込みの status 欄（`docCost=<seq>:<frameMs>`）で後から配信する。
    - ※ 1 コマ内に複数 patch が来た場合は最後の `seq` が記録されること、一時停止中は次コマが回るまで `docCost` が届かない（その間は `applyDocMs` のみ表示）ことを仕様として明記する。
- **Editor (`editor/src/bridge.ts`, `editor/src/model.ts`, `editor/src/main.ts`, `editor/src/schema-form.ts`)**:
  - `bridge.ts` の `patchDoc` の戻り値を `boolean` から `{ ok: boolean; seq?: number; applyMs?: number }` へ拡張（`ok doc=... seq=... ms=...` をパース）。
  - `model.ts` の `parseStatusLine` で `docCost=<seq>:<ms>` をパース。
  - `seq -> fieldKey` を対応付けておき、即時 `applyMs` と後着 `docCost` の合計を **フィールドキー別の `Map<string, number>`** に記録する（別スライダーへ移っても消えない）。
  - 警告閾値は既存スロットル基準（**`>= 25ms`: 注意 / `>= 120ms`: 重い更新**）と揃える。

---

## Phase 4（P2）詳細設計

### Phase 4-1. 連続パラメータ駆動の多段音声ブレンド（`engine_world`）
- **置き場所と型**:
  - `engine_world/src/AudioBlend.flix` に配置し、`App.Sustain` を直接返す純粋関数 `AudioBlend.blend(param, masterGain, layers): List[App.Sustain]` とする（`engine -> engine_world` 逆参照なし）。
- **既存 `App.withSustained` の挙動（無改造）**:
  - `App.withSustained`（`sustainOps`）は既に `volume = 0.0` の層も `keep` して `setVolume(0)` するだけで再生位置を保持するため、**`withSustained` 側は変更しない**。
  - `AudioBlend.blend` は登録された全レイヤーを常に返し、範囲外の層は `volume = 0.0` とする。
  - **ダッキング注意点（doc へ明記）**: 音量 0 の層も `AudioMixer.markSustainedBusy` で「鳴っている扱い」になるため、BGM 自動減衰（ダッキング）のトリガーになるバスには載せず、独立バス（SFX / エンジン専用等）で使う旨を API doc に明記する。
- **境界ケース仕様**:
  - `layers` が空 → `Nil`
  - `center` が非昇順 → 内部で安定ソート
  - `center` が重複 → ゼロ除算（`0.0 / 0.0`）を回避して安全に等分
  - `param` が最小 `center` 未満／最大 `center` 超過 → 端レイヤー `volume = masterGain` ＋ピッチクランプ

---

## 将来のプラグイン化に向けた境界（今回は実装しない）

本計画完了後、以下の単位で外部プラグイン化を検討する（本計画では実装しない）:
- **プロシージャル材質パック**（既に GPU 化済みの `ProceduralStone` および `RaceBuildings`）→ 境界: `ShaderDoc` + `Scene3d.withBumpField`（`uBumpStrength`）+ `Scene3d.withParams` + `DocTable`
- **アーケード車両＆コース生成**（`RaceMode` / `RaceAssets`）→ 境界: `AudioBlend` + `PostStack.withParamsFloat` + `App.withPostStackParamsFor`
- **3D グリッドダンジョン**（`DungeonMode`）→ 境界: `isBeyondFog` カリング + `withMaxPointLights` + `VirtualPad` プリセット
- **2D アクション／弾幕 STG 基盤**（`PlatformerMode` / `BossStgMode`）→ 境界: `DocTable`（`activeDocs`）+ `VirtualPad` プリセット

※ `SizeClass` 予算・`activeDocs` 配信・`App.withPostStackParamsFor` は `App`（エンジン本体）の責務として残し、プラグイン側はそれらを宣言的に利用するだけにする。

---

## 検証・ゲート方針
- **各 Phase の通常テスト**: `make check` および該当パッケージの `make test-engine`・`make test-engine_world`・`make test-render_gl` に絞って実行（全量 `make test` はリリース前ゲートのみ）。
- **エディタ検証**: `vitest` + `tsc --noEmit` + `vite build`。
- **絵が変わる項目（Phase 1-1・1-3・2-1・2-2）**: **GL / WebGPU 描き出し（`bin/fge render` GPU 経路）** で変更前後の差分画素数を計測し、ユーザーへ提示・承認を得てから基準画像を更新（`SoftRaster3d` は `bumpField` 等を反映しないため比較に使わない）。
- **Web 書き出し検証（Phase 1-3・2-1・3-1）**: `web/shader-variants.json` の再記録を行い、シェーダー本数と `export-web` 後の WASM サイズ変化を記録・確認する。
