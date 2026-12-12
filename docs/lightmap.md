# lightmap — Blender でベイクした光を 3D の部屋に貼る

lightmap ＝ 動かない物に当たる光（直接光と間接光）を前もって計算して絵にした物。柔らかい影・隅の暗がり・光の回り込みが、実行中の重さほぼ 0 で出る。
2D の `Light.lightMapPass`（2D の光を Pass に積む物）とは別。

## 使い方

```flix
let dec = LoadProgress.imageDecoder();                                                                // 読み込みの関数の頭で受け取る
let model = Model3d.load(Model3d.loader(), "assets/room.glb");   // TEXCOORD_1 → part の uvs2・法線マップの上限は project.json の "gltf": { "maxNormalSide": 1024 }
let lightmap = Texture3d.decodeUsing(dec, bytesOf("assets/room_lightmap.png")) |> Result.map(Texture3d.limitSize(1024));
// 場面の textures に model#textures と lightmap の絵を入れ、置いた物に付ける:
Scene3d.meshInstance(part#mesh, world)
    |> Scene3d.withMaterial(material)
    |> Scene3d.withLightmap({ intensity = 2.0 | Scene3d.lightmap(Texture3d.name(lm)) })
```

- 付けた物は、環境光と hemisphere を足さず、ベイクした光に動く光（点光源・スポット・スポットの影）を足す。法線マップは動く光にだけ効く。
- **ベイクに入れた光は pointLights に入れない**（同じ光で二重に照らす）。場面に足すのは動く光だけ: 懐中電灯は `spotLights` の `SpotLight`（向きと円錐を持つ）、揺れる灯りは `pointLights`。
- 使われない組み合わせ（置いた物ごとに 1 回知らせて、今の光で描く）: 材質の無い物（`Scene3d.material` で包む）・骨つき・2 本目の uv の無い形・名前が場面の textures の絵（`tex3d:`）でない物。理由は `Scene3d.Backend.lightmapWarning`。
- `Scene3d.Lightmap` は欄が増えうるので、`{ intensity = .. | Scene3d.lightmap(name) }` のレコードの更新で書く。

## 色空間と明るさ

- `Lightmap` は**線形の光の量**として受け取る（Blender・Unity・Bevy と同じ）。`colorSpace` は 8bit の絵の読み方だけを指す: `Srgb`（既定・Blender の PNG）は sRGB の区分の式で線形へ戻し、`Linear` はそのまま。
- `intensity` は線形に戻した後に掛ける倍率（`PointLight` の intensity と同じ意味。`PostProcess` の露出の stop の数ではない）。
- 3D の色は線形の量で計算する（`docs/scene3d.md` の「3D の色」）。ベイクした光は線形の量のまま動く光と足し、色を作った直後に画面の値へ戻す。
  `Srgb`・`intensity = 1` の lightmap を白い材質に貼れば、画面の値は読んだ値のまま。
- 露出の置き場所: 書き出しの「lightmap × 0.5 を sRGB で書いた PNG（読んだ後に 2 を掛ける）」と「exposure 2^0.6」は、両方とも `intensity` に入れる（2.0 × 2^0.6 ≒ 3.03）。
  `intensity` は線形の倍率なので、そのまま入れて正しい。`PostProcess.tonemappedWith` の exposureStops は画面の値に掛かるので、ここへは写さない。
- **half の絵**（`Texture3d.decodeHdr` の .hdr）は `colorSpace` を見ず線形の量として読む。1 を超える明るさ（灯りの近く）が切れず、99 % 点で割って
  8bit に収める書き出しが要らない（`intensity` は .hdr をそのまま書けば 1）。

## ベイクの時の注意（Blender）

- UV マップの 2 本目を lightmap 用にし、glTF の書き出しで UV を全部出す（`TEXCOORD_1` になる）。
- bake の margin を広く取る（2048² で 16 px 以上・margin の型は Extend）。mip のレベルが上がると、UV のアイランドの間の空き（黒）が混ざって継ぎ目が暗くなる。
  エンジンは lightmap の mip を既定で 4 レベル（0〜3）までしか読まない（2^(上限のレベル + 1) ≦ UV の島の間の px）。
  島の間が狭い lightmap（島が数千ある小物の部品で 7 px など）は、`{ maxLevels = Scene3d.lightmapLevelsForGap(7) | Scene3d.lightmap(name) }` で読むレベルを減らす（7 px で 2）。
  `Texture3d.limitSize` で lightmap を半分にしたら、島の間も半分になる（2048 で 16 px なら 1024 で 8 px → 3）。
- lightmap の PNG は sRGB で書く（Blender の既定）。

## Godot の LightmapGI を持ち込む

Godot の LightmapGI は物ごとの 0..1 の UV2 を、1 枚（か slice ごとの数枚）の atlas の中の矩形へ並べて読む（`light_data` の `user_data` の rect と slice）。

- **絵**: Godot の `.exr` は読まないので、slice ごとに Radiance の `.hdr` へ書き出す（GDScript で RGBE を書く・`oiiotool in.exr -o out.hdr`）。
  `Texture3d.decodeHdr` で読む。slice（層）は engine に配列の絵が無いので、slice ごとに別の絵（名前）にする
- **矩形**: UV2 は Godot のまま書き出し、物ごとの矩形を `{ uvRect = { position = Vec2.v2(x, y), size = Vec2.v2(w, h) } | Scene3d.lightmap(name) }` で渡す
  （読む uv = UV2 × 大きさ + 位置。Bevy の `Lightmap::uv_rect`）。大きさが 0 以下・数でない矩形は絵の全部で読んで 1 回知らせる
- **無い物**: Directional（向きつきの lightmap）・LightmapProbe（動く物を照らす点）は無い。動く物は今の光（点光源・スポット・太陽）で照らす。
  動かない点光源の影だけをベイクする Shadowmask は下の節（lightmap とは別の道で、Blender ではベイクしない）
- **予算**: 2048² の half の絵は段込みで 1 枚約 43 MB。`Texture3d.limitSize(1024)` で約 11 MB
- 書き出しの見本は `spaceship_lab`（ゲームの側）の `tools/hangar.gd`（`_lightmap_hdrs` と parts.json の `lightmapRect`）

## 動かない点光源の影をベイクする（Shadowmask）

Unity の Shadowmask・Unreal の Stationary Light に当たる。点光源が動かず（明るさの揺らぎはよい）、照らされる物も動かない場面で、
灯りごとの「影に入っているか」を前もってベイクし、ベイクした物は点光源の影の地図を読まずに受ける。地図を読む回数が減るので、灯りの多い夜の場面がスマホで軽くなる。

- **ベイクする**（PC だけ・`engine_tools`）: `ShadowmaskBake.bake({ texelSize = 0.25, path = "assets/shadowmask/canal.json", maxChannels = 6 }, scene)`。
  場面は遊ぶ時と同じ灯りと点光源の影（`withPointShadows`）で、**遊ぶ時に動く物（人・車・扉・骨つきの物・MultiMesh・影を落とすビルボード）を外した物**を渡す
  （渡した物の影は全部ベイクした絵に入り、動かしても絵に残る）。JSON と、その横に `canal_0.png`・`canal_1.png`（灯り 3 本ごとに 1 枚・最大 2 枚）を書く。
  答え（`ShadowmaskBake.BakeOutput`）の `report` に、ベイクした物の数・絵の大きさ・ベイクしなかった灯りと物の数・影を落とすがベイクしない静物の数が 1 行ずつ入る。
  書けない道は `Err`。ゲームの `bin/fge task bake` などの入口から呼ぶ
- **読む**（遊ぶ側）: 読み込みで `Scene3d.BakedShadows.load("assets/shadowmask/canal.json")`（`Option` を返す）、毎コマ `withPointShadows` の**後**に `Scene3d.withBakedShadows(b, scene)`
  （`Option.map` で包む）。ファイルが無ければ何も知らせずに `None`（影の地図だけで描く）・壊れている・版が違う・絵が足りないか大きさが違う時は 1 行知らせて `None`。
  `withPointShadows` より前に呼ぶと置いた物に当てず、描き手が `@baked-order` を 1 回知らせる
- **ベイクする物**: 名前（`Scene3d.withName`・場面の中で一意）と材質があり、骨・lightmap・自分の 2 本目の uv の無い、軸にそろった平らな面の形（ボクセル・箱）。
  面ごとに頂点を持つ形にする（離れた面が頂点の番号を分け合う形は 2 本目の uv を 1 つしか持てないので、ベイクせず報告する）。
  staticGroup の中か外かは問わない。staticGroup の中の材質のある物に名前が無い・名前が重なる時は誤り。軸にそろっていない形はベイクせずに報告し、影の地図で受ける。
  2 本目の uv はエンジンが同じ形から同じ並べ方で作るので、ゲームは作らない。同じ Mesh3d を名前の違う物で何本も並べてよい（形と名前の組で控える）
- **描く時**: ベイクした物は、灯りの範囲にベイクしていない物が無ければベイクした値 × 影の濃さだけを読み、ある時は影の地図と比べて暗い方を使う。
  ベイクしていない物は今のまま地図を読む（GL・WebGPU・CPU で同じ表）。
  - 「ベイクしていない物」は、ベイクしていない置いた物・影を落とすビルボード・MultiMesh と、**ベイクしない静物**（軸にそろわない形・材質の無い物・名前の無い物）。
    静物でも灯りの範囲にあれば、その灯りはベイクした物も地図を読む（軽くならない）。どの物が数えられたかは `@baked-moving` の知らせに名前と理由（`（名前の無い物）`・`（材質なし）`・`（ベイクしていない）`）で出る。
    ベイクしない静物を「地図を読むだけの物」として数えない理由: その物が落とす影はベイクした絵に入っていて、地図にしか無いのは動いた時の影。動かないと決められないので、動く物と同じに扱う
  - ベイクした物しか受けない灯りの影の地図には、集まりの外の物・影を落とすビルボード・MultiMesh を描かない（持ち越した集まりは描くが、前のコマと中身が同じ面は描き直さない）
- **古いベイクした物**: 形（`Mesh3d.contentHash`）・world・影の地図の設定（一辺・pcfRadius・bias・normalBias）がベイクした時と違う物は影の地図へ落とし、
  動く物として数えて 1 回知らせる（`@baked-stale`）。灯りの位置か届く長さ（range）がベイクした時と違う灯りは、その灯りだけ地図で描いて知らせる（`@baked-lights`）。
  影の濃さ（strength）は描く時に掛けるので、変えてもベイクし直さなくてよい
- **遮蔽物を消す・動かすならベイクし直す**: ベイクした絵には、ベイクした時に場面にあった物の影が入っている。消した物（`@baked-missing` が名前を出す）と動かした物の、
  前の場所の影は絵に残る（動かした物は今の場所の影も地図で足される）
- **ベイクした絵が場面に無い**: `withBakedShadows` の後に場面の `textures` を差し替えて絵が外れると、どの物も地図で受けて `@baked-images` を知らせる（3 つの描き手で同じ）
- **絵の読み方**: mip のレベル 0 だけを Linear で読む（GPU は材質の絵と同じ上げ方なので mip も作るが読まない）。面の矩形の余白は 1 texel（計画の 2 texel より少ない。
  レベル 0 の Linear で読む隣は 1 texel までで、塗り分けは texel の中心で数え、隣の texel の灯りまでは見ていない — 隣で別の灯りが同じ channel に入る所は縁がにじみうる）
- **診断**: F3 の `bakedSlots`（ベイクした値で受ける灯りの枠）・`bakedMovingSlots`（そのうちベイクしていない物が範囲に入って地図も読む枠）
- **やらない事**: 太陽とスポットの影・ベイクした直接光と間接光（それは上の lightmap）・lightmap と両方を付けた物・ブラウザの中でベイクする・動く物を照らす light probe

## 場面の絵の予算

場面の絵（Texture3d）は GPU に持つ量に上限がある（既定 256 MB・64 枚）。超えると今と前のコマで使っていない古い絵から捨て、次に要る時に上げ直す（知らせが 1 回出る）。
上限に収まっている間は、しばらく使わなかった絵も捨てない（たまにしか出ない物を出すたびに mip を作り直さない）。
材質が project.json の textures の絵を読む時に作る mip つきの写しも、MB の上限に数える（枚数には数えない）。
2048² の RGBA8 の絵は mip 込みで 1 枚約 21 MB で、12 枚で 256 MB に届く。half の絵（`Texture3d.decodeHdr` の .hdr）は 1 画素 8 バイトで、同じ大きさで倍の約 43 MB。

- glb の読み込み（`Model3d.load` / `decode`）は描くのに使う絵（baseColorTexture・normalTexture）だけを読む（metallicRoughness・occlusion・emissive は読まない）。
- project.json の `"gltf"` の `maxTextureSide`・`maxNormalSide` で、材質の絵の長い辺に上限を掛ける（mip を作るのと同じ縮め方で半分にしていく）。lightmap の PNG は `Texture3d.limitSize`。
  lightmap はなめらかなので 1024 に縮めても目立ちにくい。法線マップも近くで見ない物は 1024 で足りる。
- それでも足りない時は、project.json の `scene3dTextureBudgetMB` で上限を上げる（例 512）。VRAM の少ない機械では重くなる。
- 小さな絵がたくさんある場面（部品ごとの絵・lightmap を物ごとに分けた場面）で枚数の 64 に先に届くなら、project.json の `scene3dTextureBudgetCount` で枚数の上限を上げる（例 128。texture unit の数ではなく、GPU に持っておく絵の枚数）。
