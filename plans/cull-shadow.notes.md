# WebGPU の影のカリング

## 設計

- 影を落とす MultiMesh は影のパスでは常に plain の行に入る。既存の影用パイプラインは LitVertex(false, false) を使うので、色のパスの WPO や PSX 変形は入らない。
- 光源ごとの `pass#map#view` と単位射影を格納した既存のカメラバッファを使う。カメラの外からの影を残すため、色の可視リストを共有しない。
- `withLayerCarry` で点光源の面を再利用できた時は計算しない。静的な深度のキャッシュやビルボードには手を加えない。

## 実装

- `WebGpuShadows.prepareShadows` で各面の視錐台ごとにサンプルを調べ、対象の行だけ Visibility.compact で詰める。影専用に 1 submit あたり 4 行までを確保し、それを超える行は従来の描画を続ける。
- `testShadowIndirectUsesLightFrustum` では 1,024 体のうち原点の 768 体をカメラ側、残る 256 体を画面外のスポット側に置く。Dawn の shadow の引数から 256 体を読み、デバイスエラーがないことを確認する。
- ベンチ候補は scene3d の `SCENE=field MULTI=1 VERTS=1536 COUNT=4099 LAMPS=1 MOVING=100`。太陽が全体を覆う場合は間接描画を使わない。
