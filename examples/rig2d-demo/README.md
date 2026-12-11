# rig2d プラグイン

Live2D Cubism SDK・外部 JAR・ネイティブ依存なしで動く、**100% 純粋 Flix の 2D 立ち絵アニメーションプラグイン**（`Plugin.Rig2d`）です。Desktop（WebGPU / OpenGL）と Web（WASM）の両方でそのまま動作します。

## 導入

```sh
bin/fge plugin add rig2d
```

## 主な機能（Lv1 〜 Lv3 まで段階的に使い分け可能）

1. **マルチレイヤー FK / LBS スキニング** (`fromJson` / `computeWorldBones` / `renderColorParts`)
   - 1 枚絵の軽量構成（Lv1）から、後ろ髪・腕・胴体・サイドポニー・頭・目玉の多層構成（Lv2〜Lv3）まで同じ JSON 形式で扱えます。
2. **身体の縦軸まわりの真の 3D 軸回転プロジェクタ** (`DepthProfile` / `Axis3D` / `renderColorParts3D`)
   - `Sphere`（顔・目・口）・`Cylinder`（胴体・両腕）・`Flat`（後ろ髪など奥レイヤー）のスーパー楕円プロファイルで 3D 回転＋透視投影を行い、正面 `0°` では元絵と完全一致させつつ端っこが丸く奥へ回り込む立体感を作ります。
3. **3×3 ベジェ曲面ワープデフォーマ** (`Warp3x3` / `renderColorPartsWarped`)
   - 胸元のリボンやマフラーだけの呼吸上下など、局所的な柔らかい曲面変形をボーン FK と合成できます。
4. **加速度駆動の減衰バネ物理** (`Spring` / `stepSpring`)
   - サイドポニー・スカートなどの揺れものをフレーム積分で物理追従させます。
5. **キーフレームクリップ・表情スロット・自動瞬き／リップシンク**
   - `evalClip` / `SlotBlend` / `isBlinking` / `lipSyncLevel` を標準搭載。

## デモの実行

10 層フル独立パーツ（独立前髪＋もみあげ・腕ポーズ A/B クロスフェード・3 段階瞬き・目線追従・3D 軸回転・バネ物理）のインタラクティブデモです。

```sh
cd examples/rig2d-demo
../../bin/fge run
```

- **マウス移動**: 3D 軸回転・首傾げ・黒目の視線追従・前髪＆ポニーのバネ物理揺れ
- **`A` キー**: 腕ポーズ A（下ろし）↔ 腕ポーズ B（胸前組み手）クロスフェード切替
- **`1` 〜 `5` / `Space`**: 表情＆ポーズ切り替え（通常・笑顔・驚き・考え込み・頷き）
- **`T`**: 自動リップシンク（クロスフェード補間）のオン／オフ
- **`Esc`**: 終了

### 自動リグビルドスクリプト
[scripts/build_rig.swift](scripts/build_rig.swift) に、透過処理・目線分離・10 層 `rig_chinatsu.json` 生成の手順をまとめています。
