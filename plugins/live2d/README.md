# Live2D Cubism プラグイン（`plugins/live2d/`）

`flix_game_engine` で **Live2D Cubism 5 モデル（`.moc3` + `.pose3.json` + `.motion3.json` + `.physics3.json`）** を **Desktop（WebGPU / OpenGL）** と **Web（TeaVM Wasm + WebGPU / WebGL2）** の両方で動かすためのプラグインです。

## 構成と設計方針

- **MIT 境界の厳守**: このリポジトリには Pure Flix コードと薄い Java ブリッジのみを置きます。プロプライエタリな **Live2D Cubism Core バイナリ**（`libLive2DCubismCore.*` / `live2dcubismcore.min.js`）やサンプルモデルは一切同梱しません（`.gitignore` で除外済み）。
- **エンジン本体は Live2D 非依存**: エンジン本体（`engine` / `engine_world` / `render_gl` / `engine_tools`）には汎用的な 2D テクスチャ多角形アルファマスク（`Render.alphaOnlyMask` / `Render.alphaMasked`）のみを追加し、Live2D 固有処理はすべて `plugins/live2d/` に隔離しています。
- **ゼロ JNI / ゼロ C++ ビルド**:
  - **Desktop**: JDK 22+ FFM（`java.lang.foreign.*`）で `libLive2DCubismCore.*` を直接呼び出します（`fge-live2d-bridge.jar` `--release 17` + `fge-live2d-ffm.jar` `--release 22`）。
  - **Web**: TeaVM `@JSBody`（`fge-live2d-web.jar` `--release 17`）で `window.Live2DCubismCore` をフラット配列一括転送（1 フレーム最大 7 回の境界越え＋1 エントリメモ化）で呼び出します。
- **Pure Flix + Effect 境界**: `eff Live2dCore` は起動時の `loadEvaluator(mocBytes)` のみ。ゲームの `update` / `passPlan` / `view` は完全に純粋で、Desktop・Web 共通かつ F8 スクラブ・決定性テスト（`Live2dCore.runMock`）と両立します。

```
plugins/live2d/
├── core/          Pure Flix（Live2dCore, Batch, Mask, Json, Pose, Motion, Physics, TestLive2d）
├── desktop/       Desktop 用ハンドラ（Live2dDesktop.runDesktop）
├── web/           Web 用ハンドラ（Live2dWeb.runWeb）
├── java_bridge/   --release 17 共通ブリッジ（fge-live2d-bridge.jar）
├── java_ffm/      --release 22 JDK FFM 実装（fge-live2d-ffm.jar）
├── java_web/      --release 17 TeaVM JSO 実装（fge-live2d-web.jar）
├── demo/          Desktop & Web 共通デモ（Hiyori 等を差し替えて動作確認可能）
└── setup-sdk.sh   ダウンロード済み Cubism SDK から必要ファイルだけを配置する補助スクリプト
```

---

## 1. Live2D Cubism SDK の取得と配置

Live2D Cubism Core は公式サイトから開発者ご自身でダウンロードしてください（個人・小規模法人向け出版許諾条件は [Live2D SDK ライセンス](https://www.live2d.com/sdk/license/) を確認してください）。

1. **Desktop 用**: [Cubism SDK for Native](https://www.live2d.com/sdk/download/native/) をダウンロードして展開
2. **Web 用**: [Cubism SDK for Web](https://www.live2d.com/sdk/download/web/) をダウンロードして展開
3. 展開したフォルダを `~/live2d-sdk/`（または `~/Downloads/`）へ置き、配置スクリプトを実行します：

```bash
# 例: デモフォルダへ配置（コピー。リンクにしたい場合は --symlink）
plugins/live2d/setup-sdk.sh plugins/live2d/demo
```

### 手動で配置する場合の対応表

| ターゲット | 展開元（Cubism SDK 内） | ゲーム内の配置先（`.gitignore` 対象） |
|---|---|---|
| macOS (Apple Silicon / Intel) | `CubismSdkForNative-*/Core/dll/macos/libLive2DCubismCore.dylib` | `vendor/live2d/native/libLive2DCubismCore.dylib` |
| Windows (x64) | `CubismSdkForNative-*/Core/dll/windows/x86_64/Live2DCubismCore.dll` | `vendor/live2d/native/Live2DCubismCore.dll` |
| Linux (x64) | `CubismSdkForNative-*/Core/dll/linux/x86_64/libLive2DCubismCore.so` | `vendor/live2d/native/libLive2DCubismCore.so` |
| Web (Browser) | `CubismSdkForWeb-*/Core/live2dcubismcore.min.js` | `vendor/live2d/web/live2dcubismcore.min.js` |

---

## 2. デモの実行・Web 書き出し・テスト

### ユニットテスト（Core バイナリ不要・CI 実行可）
```bash
cd plugins/live2d/core && ../../../bin/flix test
```

### Desktop デモ起動（WebGPU 既定・`FLIX_GE_BACKEND=gl` で OpenGL）
```bash
cd plugins/live2d/demo && ../../../bin/flix run
```
- **マウス移動**: 顔・視線・体の追従＋物理揺れ
- **`Space`**: 待機モーション ON / OFF
- **`Esc`**: 終了
- **`DEBUG=1`**: エンジン標準の開発ツール（`/diag`・`/perf`・F8）を有効化

### Web デモ書き出し＆ローカル確認
```bash
plugins/live2d/demo/export-web.sh
bin/fge web-serve plugins/live2d/demo/build/web
```
ブラウザで表示された URL（`?fge=fps` で FPS 表示、`?fge=webgl2,fps` で WebGL2 強制）を開きます。

---

## 3. 既存ゲームへの組み込み手順

1. `plugins/live2d/core/src/*.flix` と `Live2dRender.flix`、プラットフォーム層（`Live2dDesktop.flix` / `Live2dWeb.flix`）を参照する。
2. `flix.toml` の `[jar-dependencies]` に `fge-live2d-bridge.jar`・`fge-live2d-ffm.jar`・`fge-live2d-web.jar` を追加し、`lib/external/` に配置する。
3. `project.json` にモデルのテクスチャを登録し、Web 書き出し時の透明境界のにじみを防ぐため `web.compress.losslessImages` にパーツアトラス PNG を指定する（例: `plugins/live2d/demo/project.json`）。
4. ゲーム本体（Desktop・Web 共通）では `DemoGame.loadApp()`（[Main.flix](demo/src/Main.flix)）と同じ 4 ステップで接続する：
   - 起動時: `Fs.FileRead` + `Live2dCore.loadEvaluator` → `Resources` へ保持
   - `update`: `Live2dMotion.sampleAt` + `Live2dPhysics.step` + `Live2dPose.resolvePartOpacities` → `EvalInput` を `World` に保持
   - `passPlan`: `Live2dMask.buildPlan` → `Live2dRender.toMaskPassPlan`
   - `view`: `Live2dMask.buildSlots` + `Live2dBatch.buildBatches` → `Live2dRender.toItems`

---

## 4. オリジナル 20 パーツの Cubism Editor FREE リギング最短ガイド

[Live2D Cubism Editor FREE](https://www.live2d.com/download/cubism-editor/) で自前のパーツ PNG（例: `01_hair_back.png` 〜 `20_hair_front.png`）から `.moc3` を書き出してデモへ差し替える手順です（FREE 版の上限: アートメッシュ 100 / デフォーマ 50 / パラメータ 30 以内で十分収まります）：

1. **PSD 化＆インポート**: 20 枚の PNG を 1 枚の同サイズキャンバス（1254×1254 等）へ番号順にレイヤー配置して PSD 保存 → Cubism Editor へドラッグ＆ドロップ。
2. **自動メッシュ生成**: 全アートメッシュを選択 →「メッシュの自動生成（標準）」。
3. **クリッピングマスク設定**:
   - `07_eye_iris_l` のクリッピング ID に `05_eye_white_l` を指定
   - `08_eye_iris_r` のクリッピング ID に `06_eye_white_r` を指定
   - `15_mouth_inside` のクリッピング ID に口枠（または上下唇で閉じる構成）を指定
4. **最小パラメータ付け（まずは 8 本で十分動きます）**:
   - `ParamAngleX` / `ParamAngleY` / `ParamAngleZ`: 顔・目・眉・口・前髪をまとめた回転デフォーマ＆ワープデフォーマへ 3 点キー（-30 / 0 / +30）
   - `ParamEyeLOpen` / `ParamEyeROpen`: 0（閉じ）〜 1（開き）でまつ毛・白目を変形
   - `ParamEyeBallX` / `ParamEyeBallY`: 瞳（`07`/`08`）を上下左右へ移動
   - `ParamBreath`: 0〜1 で体・髪をわずかに上下
5. **物理設定（任意）**: 「モデリング → 物理演算・シーンブレンド設定」で前髪・横髪・後ろ髪の揺れ（`ParamHairFront` / `ParamHairSide` / `ParamHairBack`）を設定。
6. **書き出し**: 「ファイル → 組み込み用ファイル書き出し → moc3 ファイル書き出し」で `Model.moc3` + `Model.2048/texture_00.png`（必要なら `Model.physics3.json`）を出力。
7. **デモ差し替え**: 書き出したファイルを `assets/<キャラ名>/` に置き、`project.json` の `textures` と `Main.flix` の読み込みパスを書き換えるだけで Desktop / Web 両方で動作します。

---

## 5. ライセンスと配布時の注意

- **再配布禁止**: `libLive2DCubismCore.*`・`live2dcubismcore.min.js`・Live2D サンプルモデルは git コミットや OSS パッケージ配布に含めないでください。
- **Extensible Application 制限**: Live2D SDK 出版許諾では、エンドユーザーが任意の `.moc3` を自由に追加・読み込める汎用ビューア（Extensible Application）としての配布は対象外です。本プラグインは**特定のゲーム作品に組み込んだ固定モデル**の描画用途として利用してください。
