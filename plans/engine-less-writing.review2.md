# engine-less-writing 計画のレビュー 2（opus・読むだけ）

点数: **84 / 100**（review1 の 68 から。必ず直す点 1〜5 はすべて反映された。残りは「新しく足した口の中身の決め」と見込みの二重数え）

読んだ物: 改訂後の plans/engine-less-writing.md・notes の段 2b。追加の確認は review1 で引いた DocSpec の outline（--cached）だけ。.flix への grep は 0 回。

## review1 の必ず直す点の確認
1. 雛形 3D の Shapes: 「既にある物」と段 4 の載せ替えに入った。**直った**。
2. transformed と鏡: M1 に入り、行列式が負なら巻きを反転、spike は回転 180° を使う、鏡のテストも入った。**直った**。
3. 名前: box・cylinder(radius, radiusTop)・cone 別名・annulus・plane。frustum・pyramid・cuboid は足さない。**直った**。
4. Doc の場所の数・schema の生成元・型名・手書きとの境: Res の 3 行、Go は .flix だけ（java を起こさない）、DocField の関数名、生成後は人の物（流し直さない）。**直った**。
5. synonyms の衝突: 既存の組へ足す・衝突する語は guide-synonyms の後で決める。**直った**。

## 必ず直す点（残り）
1. **形の原点の位置を決める**。「原点中心」だけでは、box・cylinder の y が中心か底か読めない。雛形とゲームは y0（底）で置いている。
   推奨: Godot・Bevy・.shape.json と同じく「高さの真ん中が原点」と明記し、底に置く例（`transformed(Mat4.translate(0, h/2, 0), …)`）を doc に 1 つ書く。
   `plane(size: Vec2)` は size.x→X、size.y→Z と書く。
2. **Doc M0 の口は「数十行」で済まない**。DocSpec には JSON を読む（read・loadOr）と schema を書く（toSchema）しか無く、**値を JSON へ書く物が無い**。また FileCheck（docPath・schemaPath・linesOf・schema）は seed を持っていない。
   要る物:
   - `DocSpec.toJson(spec, seed)` を Access の種類ごと（Text・Number・Whole・Flag・Hex・rgb・vec2・keyList・choice・record）に書く。
   - `version` の鍵を書く（versionLines が読む）。
   - FileCheck に seed の JSON を持たせる。
   テストは「書いた JSON を read すると言う行が 0 で、値が seed と同じ」を種類ごとに 1 本。
   DocRow.docRow（spec の無い Doc。例 PlacesDoc）は対象外と明記する。
3. **scaffold が Res を書き換えられない時の決め**。Res の書き方はゲームごとに違う（例 `withLook`）。Go が字で 3 か所へ差し込む時に見つからなければ、書かずに「足す 3 行」を出して止める、と決めてテストに入れる。
   終わりに次の 1 手（`bin/fge task doc-schema` で JSON と schema を書く）を出す。Doc の JSON と schema のファイル名の決まりも書く（雛形は `assets/mygame.game.json`・`game.schema.json`）。
4. **見込みの Doc の二重数え**。notes の「約 6k tok」は JSON 3 本を含んだ数。M0 2.5k と scaffold 3.5k を足すと 6k の 100% になる。
   scaffold は引数を打つ分が残り、LookDoc の record・choice は対象外なので、約 1.5〜2k が妥当。

## 直すとよい点
- 雛形 Shapes の「薄い包みを残すか」は決めておく。包み（cx/cz/y0/yaw）が残ると、担当はそれを写してまた広げる（お題 C で起きたこと）。推奨は包みを消し、雛形の呼び手を Mesh3dShapes＋transformed へ直す。
- 6 の「render が名前を Flix から取る」は java を起こす。`bin/fge render` の使い方の表示が遅くならないかを決める。遅くなるなら project.json の shots は残し、門で Shots の表と照らす。
- 3 の `snd build --check` で Sound.flix の enum 名を Go が字で読む所は、読み方を決める（`refactor` の索引から取るか、seName の match を字で読むか）。
- Mesh3dShapes の見込み 3k は、雛形に Shapes があってもゲームが 76 行書いた事実からの数。載せ替え後も Models 側の呼びは残るので、2〜2.5k の方が堅い。

## 見込み
hitPlane 約 0.8〜1k + Mesh3dShapes 約 2〜2.5k + Doc M0 約 2.5k + scaffold 約 1.5〜2k + sounds/shots 約 1.5〜2k + UiButton 約 0.5k ≒ **約 9〜10k tok（約 1.2〜1.4 分）**。
10〜12k は上限側。12k は Doc の二重数えを含む。
