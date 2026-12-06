# 小さな写しの整理（監査表 7）引き継ぎメモ

## 寄せた
- clamp01: Color・AudioMixer・SoftRaster3d・SoftRaster3dLight（生成元 LightModel3d.Codegen を直し make gen-light3d）を Num.clamp01 へ。
- 整数 clamp: SoftRaster.clampI・ScreenEffects.clampInt を Num.clampInt（lo, hi, x の順）へ。
- pi: LightModel3d・FreeCamera3d・PostStack.Internal.Waves の写しを Num.pi へ。PortableMath.pi・Arc.tau は pub なので残し、本体を Num.pi()/Num.tau() の 1 行にした。
- Color.mix と Daylight.mixColor: mixColor の本体を Color.mix(a, b, Num.clamp01(f)) に。
- ハッシュ: ContentHash に fnv1aStep・finalize を足し、ShadowMaps・WebGpuShadowBoards の写しを消した。SpecKey.hashStep は ContentHash.mix と同じ式なので mix へ。
- Flow.escape は Yarn.escape（pub にした）へ。向きは app → story（逆だと L1 が増える）。
- Makefile bench-common に hd2d_town・web_engine_compare。docs/performance.md §7 を今のコードに合わせた。

## 残した
- PxTerrain.bayer4: 負の座標で abs の余りと & 1 の周期が違い、絵が変わる。
- ShaderDoc.bayer4Index: Field の式の木を作る物で別物。
- TestLightAnalytic.clamp01: 期待値を独立に作るため。
