# engine-less-writing 計画のレビュー 1（opus・読むだけ）

点数: **68 / 100**（方向は正しく、汎用性の選び方も良い。ただし既存の口・雛形・語の表と重なる所の確認が抜けていて、Doc の生成は今の形だと「正の元が 2 つ」になる）

引いた物: refactor search/outline/show（--cached）で Mesh3d・Ray3d・Grid・DocSpec・DocField・UiWidget・TextDraw・ZStack・雛形 3D の Shapes/GameDoc/Shots/Sound。
.flix へ grep したのは 1 回だけ（templates/game-starter-3d/src/Res.flix で docRows と Doc の行を拾った。refactor で引くべきだった。所見は変わらない）。
JSON・md・project.json・shape.schema.json は grep・python で読んだ。

## 必ず直す点

1. **雛形 3D に Shapes.flix が既にある**（`templates/game-starter-3d/src/Shapes.flix`: facing・frustum・box・slab・flat・disc。cx/cz/y0/yaw つき）。
   ゲームの Shapes 76 行はこれを写して広げた物。計画は「engine に無い」としか書いていない。
   M3 に「雛形 3D の Shapes を engine の口へ載せ替え、雛形から消すか薄くする」を入れる（入れないと雛形と engine に同じ物が 2 つ残る）。
2. **原点中心にするなら、多角形の列を行列で動かす口が要る**。Mesh3d に transform の口は無い（outline で確認）。
   塔＝箱＋錐のように 1 つの Mesh3d へまとめる時、置き場所を Instance の Transform で決めると物の数だけ描く数が増える。
   `Mesh3dShapes.transformed(m: Mat4, polys): List[Polygon]`（名前は要相談）を M1 に入れる。
   さらに「spike は cone を Transform で上下反転」は誤り: 鏡の変換は巻きを裏返す（行列式が負）。transformed は行列式が負なら巻きを反転する、を決めとテストに書く。
3. **名前を engine の既存の語にそろえる**。`docs/shape.schema.json`（.shape.json）は既に `box`・`cylinder`（radius・radius_top）・`quad`・`sphere`・`torus` を使い、RawDraw.box・Collider3d.box もある。
   - `cuboid` → `box`（engine の中で同じ物に 2 つの名前を付けない。Bevy より自前の語の一致が先）。
   - `frustum` は既存の `Frustum`（カメラの視錐台）と衝突し guide でも混ざる。`cylinder(radius, radiusTop, height, segments)`（Godot CylinderMesh・.shape.json と同じ）1 つで円柱・円錐台・円錐を覆い、`cone` は radiusTop=0 の別名に。
   - `pyramid(sides…)` は `cone` の segments=sides と同じ（多角形ごとに平らな法線なので見た目も同じ）。足さない。
   - `ring`（Annulus を挙げている）→ `annulus`。`quad` の上向きは Godot QuadMesh（Z 向き）と食い違う。上向きの板は `plane`（Godot PlaneMesh・Unity Plane・Bevy Plane3d）か、.shape.json の quad の向きに合わせる。
4. **Doc の生成は 1 欄の場所を数え直す**。Rec・defaultRec・spec・JSON の 4 か所に加え、Doc 1 本ごとに `Res` の型の欄・`Res` の defaults・`Res.docRows` の 1 行がある（雛形 AGENTS.local.md の Doc を足す手順もそう書いている）。生成の範囲に Res を入れるか、入れないなら見込みから外す。
5. **schema の生成元は Flix**（各ゲームの `src/dev/DocSchemas.write` → `DocSpec.writeSchemas` → `DocSpec.toSchema(spec, seed)`。project.json の tasks の `doc-schema`）。
   Go から「既存の生成を呼ぶ」は java を起こすことになる。Go の docgen は .flix だけを書き、schema は今の task のまま、と境を明記する。
6. **型の一覧が DocField と合っていない**。DocField には hex・rgb・vec2・keyList・choice・record・group・range・label がある（`color` と `enumOf` は無い名前）。
   docdef の type 名は DocField の関数名と同じにする（hex/rgb/vec2/choice/record）。choice は Flix の enum と nameOf が要るので M1 の外と明記。
7. **生成物と手書きの境**: LookDoc の `postOf` のように Doc の mod に手書きの関数が同居している。生成した mod を上書き禁止にするなら、手書きは別 mod（例 `LookDocExt`）へ、の決めが要る。決めないと gen の流し直しで消えるか、人が直して --check が赤くなる。
8. **guide の語が既存の組と衝突する**。`docsearch-synonyms.json` に既に `['ボタン','button','ui','ゲーム画面','ハード','pad']`（UI とゲームパッドの混在）と `['設定','config','settings',…]` がある。
   計画の ["ボタン","button",…,"パネル"] と ["設定値","config",…] は 1 語 1 組を破る。guide-synonyms の worktree が入った後に、既存の組へ足すか割るかを先に決める。

## 直すとよい点

- **Doc は「生成」より先に「場所を減らす」**: 一番大きい手書きは JSON 3 本 180 行（python で 3 回 約 3k tok）。既定値は defaultRec にあるので、`doc-schema` の task が「Doc の JSON が無ければ seed から書く」（`DocSpec.writeMissingDocs` のような Flix の口・数十行）だけで JSON の手書きが消える。M0 として最初に入れる。安く、全ジャンルに効き、正の元が増えない。
- **docdef を残す再生成より、1 回だけの scaffold を推す**: `bin/fge doc new <名前> title:text="My Game" speed:float=3.0[0,10] …` が .flix（Rec・defaults・spec・Res への 3 行）を 1 回書くだけにすれば、docdef と生成物の二重・上書き禁止・--check・既存ゲームの移行が全部要らない。欄を足す時は `bin/fge doc add-field` か手書き。73k の削減は初稿の量なので、再生成は効きが薄い。
- **名前の重複（候補 3）も「消す」が先**: Shots は `names()` と `sceneOf` の match の 2 か所に名前がある。雛形の Shots を `List[(String, …)]` の表 1 枚にすれば Flix の中の重複が消える。project.json の shots は「写し」とコメントにある通り、`bin/fge render` が Flix から名前を取れるなら消す方が良い（`// shots:begin` の目印は新しい流儀を増やす）。sounds は snd build が書くので計画どおりで良い。
- **hitPlane の表裏**: 計画は「始まりが面の裏は None」だが、同じ mod の hitTriangle は表裏とも当たる。Unity Plane.Raycast も向きを問わない。表裏とも当たり、normal はレイの来た側を向く、にそろえる（床を下から見る視点でも選べる）。テストは「裏から当たる」に変える。
- **Grid の升 ⇔ 座標は既にある**: `Grid.cellCenterOf(tileSize, cell)`・`Grid.cellAt(tileSize, pos)`・`Grid.cellAtCentered`。M2 で足す物は無い。3D は (x, z) を Vec2 として渡す、を guide の 1 行に書くだけ。
- **UiButton は小さく削る**: `TextDraw.centered`/`centeredAt` が既にあるので `centeredLabel` は作らない。`UiButton.make` の `make` は「部品から組み立てる」で合うが、Godot/Unity に合わせ `UiButton.button`/`UiButton.of` より `make` のままで良い。宣言 UI（UiDoc の .ui.json）でボタンが書けるので、guide の行はそちらも並べる。
- **常駐の早見表の行 68** は「3D の形 → .shape.json + bin/fge shape」。notes にある通り Blender が要る場面では使えない。Mesh3dShapes を入れたら、この行を「コードで作るなら Mesh3dShapes・Blender があれば .shape.json」と直す（行を足すのではなく直す）。
- **見込みの二重数え**: 「道具に気づかなかった」約 5k tok の案内は、コミット 73d22df85 で雛形 3D の AGENTS.local.md に既に 1 行入った（Grid・FlowField・Hash01・Emit・Curve.Ease・Lifetime）。計画の上積み 2 分からこの分を外して数え直す。
- テストの数の誤り: cylinder（n 分割・蓋つき）は多角形 n+2・三角形 4n−4（4n ではない）。テストは数そのものより「閉じている（各辺がちょうど 2 面で共有）」と「外向き」を見る方が壊れにくい。
- 置き場の書き間違い: `engine/src/scene3d` ではなく `src/engine/scene3d`。
- guide の受け入れの問い: 「角錐 コードで」「button 1 行」「doc 欄を足す」は担当が打つ言葉より計画の言葉に寄っている。担当は API を探す時に英語の短い語を打ちやすい: 「cylinder mesh」「primitive mesh」「raycast plane」「mouse pick ground」「pathfinding grid」「button」「json config」を足す。
  問いは bench の transcript で担当が実際に打った語（guide・grep の引数）から 3 つ以上取ると良い。

## 順の推奨

1. hitPlane（最小・独立）と Mesh3dShapes M1（box・cylinder・plane・transformed と巻きのテスト）を並べる → 2. Doc M0（JSON を seed から書く・Flix）→ 3. snd build の sounds 書き出し → 4. 雛形 3D の Shapes の載せ替えと早見表の行 68 の直し → 5. Doc の scaffold（1 回書く形）→ 6. Shots の表 1 枚化 → 7. UiButton（任意）。
見込み: 14〜16k tok は 73d22df85 の分と、Doc 生成を scaffold に替えた分を引くと 約 10〜12k tok（約 1.5 分）が堅い。

## 人に決めてほしい点への推奨

1. **原点中心＋変換（案）を推す**。Godot・Unity・Bevy・.shape.json みな原点中心。ただし transformed（鏡なら巻き反転）を同時に入れること。cx/cz/y0/yaw は雛形 3D の薄い包みに残すかどうかで決める（engine には入れない）。
2. **docdef は作らない（json も .star も）を推す**。JSON は Flix の seed から書く M0、.flix は 1 回だけ書く scaffold。どうしても表を残すなら json（Go で読みやすく schema も付けられる）。.star は snd の作曲の DSL なので Doc の宣言には合わない。
3. **升の盤を入れない判断に賛成**。Grid.cellCenterOf / cellAt が既にあるので Grid にも足さない。hitPlane＋Grid＋Mesh3dShapes.box の組で 3D の高さつき盤は 10 行前後になる、を guide の例 1 つで見せる。
4. **「盤・経路」の 1 行は条件つきで賛成**。Grid・GridSearch・FlowField は RPG・SRPG・ローグライク・RTS でも使う汎用の部品で、お題寄りではない。ただし雛形 3D の AGENTS.local.md に既に同じ 1 行があるので、core に足すのは「雛形を使わないゲームでも引かれていない」と測れた後にする。足すなら行 55 の guide の行に例語として「盤・経路」を混ぜる形で、行は増やさない。
