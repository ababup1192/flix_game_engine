# ゲームが自作しなくて済む engine の口（お題 C の 73k tok から）

根拠: plans/bench-td-volume.notes.md・レビュー plans/engine-less-writing.review1.md（68 点）。品質に要る物（型・テスト・WhyNot）は削らない。減らすのは「engine にあるべき物を毎回自作する量」だけ。
確認ずみ: Mesh3d は fromPolygons/fromArrays のみ（変換の口なし）・Ray3d に hitPlane なし・UiButton 相当なし。
既にある物: 雛形 3D の templates/game-starter-3d/src/Shapes.flix（facing・frustum・box・slab・flat・disc）・docs/shape.schema.json の box/cylinder(radius・radius_top)/quad/sphere/torus・Grid.cellCenterOf(tileSize, cell)/cellAt/cellAtCentered・TextDraw.centered/centeredAt・コミット 73d22df85 で雛形 3D の AGENTS.local.md に入った「Grid・FlowField・Hash01・Emit・Curve.Ease・Lifetime」の 1 行。

## 採否と順（レビューの推奨順）
| 順 | 項目 | 採否 |
|---|---|---|
| 1a | Ray3d.hitPlane | 採る（最小・独立） |
| 1b | Mesh3dShapes M1（box・cylinder・plane・transformed） | 採る |
| 2 | Doc M0: doc-schema の task が JSON を seed から書く | 採る（Flix 側・安く全ジャンル） |
| 3 | snd build が project.json の sounds を書く | 採る |
| 4 | 雛形 3D の Shapes 載せ替え・早見表の 3D 形の行を直す | 採る |
| 5 | Doc の scaffold（`bin/fge doc new`・1 回だけ書く） | 採る |
| 6 | Shots を表 1 枚にする・render が名前を Flix から取る | 採る |
| 7 | UiButton | 任意（小） |
| - | 升の盤（terrainOf・worldX/topY）・Grid への足し | 入れない（Grid.cellCenterOf/cellAt が既にある） |
| - | docdef（json も .star も）・再生成・--check | 作らない |
| - | 早見表（agents-pack）へ「盤・経路」の行 | 足さない（常駐の早見表にお題に寄った物を入れない・雛形 3D に既に 1 行ある） |

## 1a: Ray3d.hitPlane（M1・小）
- 置き場: src/engine/scene3d/Ray3d.flix。`hitPlane(r, maxDistance, point: Vec3, normal: Vec3): Option[RayHit]`（Unity Plane.Raycast・Godot Plane.intersects_ray）。**表裏とも当たる**（同 mod の hitTriangle・Unity と同じ）。normal はレイの来た側を向く。平行・maxDistance 超えは None。床を下から見る視点でも選べる。
- テスト（TestRay3d）: 正面・斜め・裏から当たる（normal が来た側）・平行・maxDistance 超え・始まりが面の上。
- 消える行: BoardCam.spotUnder の手計算（約 20 行）。升への変換は既存の `Grid.cellAt(tileSize, Vec2{x, z})`（3D は (x, z) を Vec2 で渡す）。guide の例に「hitPlane + Grid + Mesh3dShapes.box で高さつき盤は 10 行前後」を 1 つ置く。見込み 約 1k tok。

## 1b: Mesh3dShapes（M1〜M2）
- 置き場: **src/engine/scene3d/Mesh3dShapes.flix**（engine 層＝Vec3/Mat4/Color/Mesh3d だけに依存）。Mesh3d は大きいので別 mod。
- 形は**原点中心（y も真ん中。底ではない）・Y 上・左手系・外から見て時計回り**。box・cylinder・cone は y が -height/2〜+height/2。底を地面に置くには `transformed(Mat4.translate(0, height/2, 0), polys)`（doc に例を 1 つ書く）。`plane(size: Vec2)` は size.x が X・size.y が Z の向きで、y=0 に置く。置き場所は呼ぶ側が Transform で決める。名前は engine の既存の語（RawDraw.box・Collider3d.box・shape.schema.json）にそろえる:
  - `box(size: Vec3, color): List[Polygon]`
  - `cylinder(radius, radiusTop, height, segments, color)`（Godot CylinderMesh・shape.schema.json と同じ。radiusTop=0 で円錐・radius≠radiusTop で円錐台・蓋つき）。`cone(radius, height, segments, color)` は radiusTop=0 の別名。
  - `annulus(inner, outer, segments, color)`（平たい輪。Bevy Annulus）
  - `plane(size: Vec2, color)`（上向き。Godot PlaneMesh・Unity Plane。.shape.json の quad とは向きが違うので quad の名は使わない）
  - 足さない: `frustum`（カメラの Frustum と衝突）・`pyramid`（cone の segments=sides と同じ）・`cuboid`（box と同じ物の別名）。
- **`transformed(m: Mat4, polys): List[Polygon]`**（多角形の列を行列で動かす）を M1 に同時に入れる。塔＝箱＋錐を 1 つの Mesh3d にまとめられ、Instance の数（描く数）が増えない。**行列式が負（鏡）の時は巻きを反転する**（決めに書く）。下向きの錐（spike）は「cone を上下反転する鏡」ではなく、回転 180°（行列式 +1）の `transformed` を使う、をドキュメントに書く。
- テスト（engine/test/TestMesh3dShapes.flix・1 テスト 1 アサート・数より性質）: 閉じている（各辺がちょうど 2 面で共有）・外向き（面の法線と重心→面の内積が正）・境界の箱が size どおり・segments<3 は 3 へ丸める・cylinder の多角形は n+2（三角形 4n−4）・transformed: 移動・回転で外向きのまま・**鏡（scale x=-1）で巻きが反転して外向きのまま**・fromPolygons に通る。
- 段階: M1 box・cylinder（cone 込み）・plane・transformed → M2 annulus → M3 案内（modules/engine.md・api-digest・guide の語）。
- 消える行: ゲームの Shapes.flix 76 行のうち約 60 行。見込み 約 3k tok。画素の差は新規なので出ない。載せ替える時は前後の画素差を先に出し、差が出たら入れる前に止めて報告。
- 汎用性: ジャンルを問わない（RPG の小物・試作・デバッグ・3D 全般）。

## 2: Doc M0（JSON を seed から書く）
- 問題: 一番大きい手書きは JSON 3 本 180 行（python 3 回 約 3k tok）。既定値は既に defaultRec にある。
- 口（Flix）: `DocSpec.writeMissingDocs(...)`（名前は要相談。既存の `writeSchemas` の隣）。**数十行では済まない**。要る物: ① 種類（text・int・float・list など欄の型）ごとの `DocSpec.toJson`（seed→JSON。今は schema 用の toSchema しか無い）② JSON の `version` の鍵 ③ `FileCheck` の seed の JSON（check と書く中身を同じ値にする）④ 種類ごとの往復テスト（書く→loadOr で seed と一致）。`DocRow.docRow` は対象外（Res の行は scaffold 側）。project.json の task `doc-schema`（各ゲームの `src/dev/DocSchemas.write` → `DocSpec.writeSchemas`）が、**Doc の JSON が無ければ seed から書く**。あれば触らない（人が直した値を消さない）。schema の生成元は今のまま（Flix）。
- 正の元は増えない（seed の 1 か所）。
- テスト: JSON が無い→書かれる・あれば触らない・種類ごとに書いた JSON を loadOr で読むと seed と一致・version の鍵・schema は従来どおり。
- 見込み: 実装が重い分、採れる量は約 2k tok（JSON の手書き 3k のうち。全ジャンルに効く）。

## 5: Doc の scaffold（1 回だけ書く）
- docdef は作らない（表と生成物の二重・上書き禁止・--check・既存ゲームの移行が要らなくなる）。
- `bin/fge doc new <名前> title:text="My Game" speed:float=3.0[0,10] …`（Go。go/internal/scaffold の隣）。**.flix を 1 回だけ書く**: `src/doc/<Name>Doc.flix`（Rec・defaultRec・defaults・spec・file）と、**Res への 3 行**（型の欄・defaults・`Res.docRows` の 1 行）。JSON と schema は M0 の task が書く（Go は schema を呼ばない＝java を起こさない。境: Go は .flix だけ）。
- 型名は DocField の関数名と同じ: text・textList・int・float・bool・hex・rgb・vec2・range・label。choice・record・group は M1 の外（enum と nameOf が要る・手書き）。
- **Res の 3 か所（型の欄・defaults・`Res.docRows`）を見つけられない時は、何も書かずに止める**: 足す 3 行を標準出力へ出し、次の 1 手（その 3 行を Res.flix へ貼ってから `doc new` を流し直す）とファイル名の決まり（`src/doc/<Name>Doc.flix`・mod 名は `<Name>Doc`）を出す。壊れた Res を半端に書き換えない。
- 手書きの関数が同居する（LookDoc.postOf など）ので、生成後の .flix は人の物（上書きしない・流し直さない）。欄を足すのは `bin/fge doc add-field` か手書き。
- 見込み: M0 と重なる JSON の分を除き、欄の 3 か所（Rec・defaultRec・spec）＋Res 3 行を打たない分 約 1.5〜2k tok。
- テスト（Go）: 表→golden の Flix（欄の型ごと）・不正（重複 key・default の型違い・範囲外）で止まる・既存ファイルは上書きしない・生成した .flix が型検査を通る 1 本。

## 3 と 6: 名前の重複
- 音（3）: `bin/fge snd build` の終わりに project.json の sounds を art/*.snd.star の名前から書く（既存項目は保つ・path は atelier/ の WAV）。Sound.flix の enum は生成しない。`snd build --check` で「enum の名前と sounds の差」を報告。
- 場面（6）: 雛形の Shots が `names()` と `sceneOf` の match で 2 か所に名前を持つので、`List[(String, …)]` の**表 1 枚**にして Flix の中の重複を消す。project.json の shots は写しなので `bin/fge render` が Flix から名前を取れるなら消す。`// shots:begin` の目印は作らない。scenes.json は説明の行だけ手書き。
- テスト（Go）: sounds の書き出し（足す・既にあれば何もしない・JSON の並びが崩れない）・--check。見込み 約 2k tok。

## 4: 雛形 3D の載せ替え・早見表の直し
- templates/game-starter-3d/src/Shapes.flix を Mesh3dShapes の口へ載せ替える（cx/cz/y0/yaw つきの薄い包みは**消す**（呼ぶ側が transformed で置く））。雛形と engine に同じ物が 2 つ残らないようにする。触るテンプレは game-starter 2D・3D だけ。
- 常駐の早見表の「3D の形」の行（`.shape.json + bin/fge shape`・Blender が要る）は、**行を足さず直す**: 「コードで作るなら Mesh3dShapes・Blender があれば .shape.json」。

## 7: UiButton（任意・小）
- engine_world に `UiButton.make(ctx, press, rect, label, style)`（枠・地・字・押す範囲を 1 回で）。`panel` も同 mod。**`centeredLabel` は作らない**（TextDraw.centered/centeredAt が既にある）。新しいレイアウト機構は入れない。宣言 UI（UiDoc の .ui.json）でもボタンが書けるので、guide にそちらも並べる。見込み 約 0.6k tok。

## guide で引ける語（足す語の一覧だけ・表は触らない）
表（bin/lint-rules/docsearch-synonyms.json）は worktree guide-synonyms が編集中。**1 語 1 組を守るため、新しい組を作る前に既存の組へ足す形にする**。衝突は guide-synonyms が入った後に差分で決める:
- 既存の組に足す: 「三角形・多角形」の組へ mesh・メッシュ・procedural・プロシージャル・primitive・プリミティブ・組み込み形状。レイ・ray・raycast・picking・ピック・クリックで選ぶ は既存に無いか先に確認し、あれば足す・無ければ新しい組 1 つ。
- 衝突に注意（足さずに決める）: `ボタン/button`（既存は UI とゲームパッドの混在の組）・`設定/config/settings`（既存の組あり。設定値・parameter・balance・ScriptableObject・Resource・inspector はその組へ）・`箱/box`（当たりの組と重なる）・`シーン/scene/shot`。
- 新しい組の候補（既存に無いのを確かめる）: [円柱 cylinder シリンダー 筒 円錐 cone コーン 角錐 pyramid]・[輪 annulus ドーナツ torus]・[経路 pathfinding path 最短 BFS A* ナビゲーション NavMesh]。
- docs/modules の説明に入れる業界の語: engine.md（Mesh3dShapes: プリミティブ・BoxMesh・CylinderMesh・PlaneMesh・GameObject.CreatePrimitive・Bevy の Cuboid/Cylinder/Cone）・Ray3d.hitPlane（Plane.Raycast・intersects_ray・床をクリックで選ぶ）・Doc の節（設定値を JSON に出す・ScriptableObject・Resource）・ui.md（押せるボタン・GUI.Button・Button ノード）。
- 受け入れの問い（`bin/fge guide <語>` の上位 3 件に入る）。英語の短い語と、bench の担当が実際に打った語（notes: prism/cylinder/pyramid の search・FlowField・GridSearch・Grid）を含める:
  - Mesh3dShapes: `cylinder mesh`・`primitive mesh`・`box mesh`・`prism`・`pyramid`・「円柱 メッシュ」
  - hitPlane: `raycast plane`・`mouse pick ground`・「マウスで床の升を選ぶ」
  - Doc M0/scaffold: `json config`・`doc field`・「文言を JSON に出す」
  - snd/shot: 「効果音を足す」・`add sound`・`new scene`
  - UiButton: `button`・`clickable box`・「HUD パネル」
  - 案内だけの分（既存）: `pathfinding grid`・`flowfield`・「敵が道を進む」・`weighted random`
  - 注意: transcript の語は notes の記述からの抜き出し。実装担当が transcript の guide・grep の引数から 3 つ以上を実測で足す。

## 見込み（二重数えを直した）
- 案内だけの分（約 5k tok）は 73d22df85 で雛形 3D の AGENTS.local.md に既に入ったので上積みから外す。
- 採れる分: hitPlane 約 1k + Mesh3dShapes 約 3k + Doc M0 約 2k + scaffold 約 1.5〜2k + sounds/shots 約 2k + UiButton 約 0.6k ≒ **9〜10k tok（約 1.2〜1.4 分）が堅い**（JSON の分は M0 だけに数え、scaffold には入れない）。
- 検証: 絞った `make test-<name>`・Go は `go test ./internal/<pkg>`・全量はリリース直前だけ。実装前にレビュー役で 80〜90 点にし、実装後に仕様漏れとリファクタ余地を見る。java・go・make を回す担当は同時に 1 人。

## 人へ確かめる点（レビューの推奨で書いた・最終は親が確認）
1. 形は原点中心＋Transform（transformed と鏡の巻き反転を同時）。雛形の cx/cz/y0/yaw の薄い包みは消す。
2. docdef は作らない。M0（JSON を seed から書く）＋ scaffold（.flix を 1 回）。
3. 升の盤は入れない・Grid にも足さない。
4. 早見表（agents-pack）へ「盤・経路」は足さない。3D の形の行を直すだけ。
