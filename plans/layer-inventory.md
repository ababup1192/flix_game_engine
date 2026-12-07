# レイヤーとモジュールの棚卸し（読むだけ・12-06）

材料: 索引（`bin/fge refactor index --rebuild` / `--decls`・12-06 05:19）の `build/refactor/spans-resolved.{tsv,decl.tsv}`、`usages --unused --all`、各 flix.toml。
集計台本は scratchpad の inv.py 系（py3）。実体のパスで数え、engine_full の symlink 544 本は二重に数えていない。
**数え方の注意**: 索引は engine 本体・engine_world・engine_tools・render_gl の src と test。engine_web と engine_full/src/full は索引に入らない（engine_web は索引を作れない）ので、行・def・pub は正規表現、参照は `Mod.` の字の出現で見積もり。
ゲーム・テンプレート・bench からの参照は参照数に入らない（「外から使われない」は engine の中と test から見た値）。
参照は def 呼び・型の使用・case の組み立てとパターンのうち engine の宣言に解決できたものだけ（標準ライブラリと Java は除く）。

## 1. レイヤーごと（src。test は別列）

| レイヤー | src ファイル | src 行 | def | pub def | うち pub かつ Internal | Internal の def 割合 | 型（enum+alias） | case | モジュール数 | test ファイル | test 行 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| engine | 155 | 28,690 | 2,812 | 1,401 (49%) | 344 | 33% | 410 | 657 | 95 | 103 | 17,437 |
| engine_world | 204 | 38,888 | 3,757 | 1,853 (49%) | 339 | 28% | 649 | 565 | 141 | 154 | 23,752 |
| engine_tools | 46 | 9,492 | 688 | 286 (41%) | 92 | 25% | 102 | 45 | 21 | 47 | 5,863 |
| render_gl | 139 | 35,204 | 3,260 | 1,613 (49%) | 306 | 18% | 472 | 550 | 41 | 89 | 15,581 |
| **4 層の計** | 544 | 112,274 | 10,517 | 5,153 (48%) | 1081 | 26% | 1633 | 1817 | 298 | 393 | 62,633 |
| engine_web（索引外・正規表現） | 8 | 1,424 | 198 | 23 | - | - | 5 | - | - | - | - |
| engine_full 自前の src/full（索引外・正規表現） | 3 | 1,071 | 81 | 14 | - | - | 12 | - | - | - | - |
| engine_full の他 | 544 本はファイル単位の symlink（二重に数えない） | | | | | | | | | | |
| engine_core / engine_ecs / render_core | .flix 0 本（artifact と lib だけの殻） | | | | | | | | | | |

注: 索引の def は module の中の `def` 宣言（local def は含まない）。pub は宣言行の `pub` の字で判定。Internal は宣言名の mod の道に `Internal` を含むもの。型の pub 率は engine 64%/engine_world 70%/engine_tools 52%/render_gl 62% 前後（enum+alias）。

## 2. モジュール上位 30（行数順。モジュール = 宣言名の頭の語）

| # | レイヤー | モジュール | 行 | ファイル | def | pub | Internal def | 外モジュールからの参照（src） | 同（test） | 使うレイヤー（src の参照数） | 外から使われない pub（参照0/テストのみ/同mod内） |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | render_gl | Render3d | 17,287 | 71 | 1666 | 763 | 142 | 226 | 2010 | render_gl:226 | 13/84/62 |
| 2 | engine_world | App | 7,454 | 21 | 687 | 371 | 359 | 123 | 1069 | engine_world:123 | 45/120/30 |
| 3 | render_gl | RenderPaint | 3,936 | 14 | 313 | 148 | 235 | 129 | 177 | render_gl:129 | 4/7/6 |
| 4 | engine | ShaderJson | 3,657 | 14 | 415 | 92 | 344 | 7 | 106 | engine_tools:5, render_gl:2 | 2/7/16 |
| 5 | engine | Scene3d | 3,261 | 22 | 406 | 314 | 184 | 1331 | 2673 | render_gl:748, engine_tools:317, engine_world:138, engine:128 | 3/61/13 |
| 6 | render_gl | RenderFrame | 2,673 | 5 | 235 | 99 | 171 | 116 | 445 | render_gl:116 | 0/6/5 |
| 7 | engine_world | Flow | 2,440 | 7 | 278 | 98 | 53 | 156 | 164 | engine_world:156 | 5/3/10 |
| 8 | engine_tools | SoftRaster3d | 2,438 | 13 | 190 | 102 | 69 | 15 | 60 | engine_tools:15 | 1/10/27 |
| 9 | engine_tools | SoftRaster | 2,318 | 10 | 157 | 65 | 96 | 123 | 116 | engine_tools:123 | 2/3/6 |
| 10 | engine | LightModel3d | 2,312 | 4 | 185 | 29 | 2 | 51 | 195 | render_gl:41, engine_tools:10 | 0/7/0 |
| 11 | engine_world | Render | 2,132 | 6 | 182 | 115 | 82 | 526 | 690 | engine_world:526 | 9/24/7 |
| 12 | engine_world | PostStack | 1,990 | 6 | 269 | 80 | 197 | 21 | 371 | engine_world:21 | 7/37/1 |
| 13 | engine_world | PhysicsWorld2d | 1,966 | 6 | 193 | 63 | 145 | 27 | 175 | engine_world:27 | 9/17/1 |
| 14 | engine | ShaderGen | 1,958 | 3 | 135 | 27 | 35 | 41 | 193 | render_gl:37, engine:4 | 0/5/1 |
| 15 | engine | Gltf | 1,937 | 4 | 181 | 32 | 154 | 12 | 113 | engine:12 | 1/3/4 |
| 16 | render_gl | ShaderAst | 1,806 | 4 | 291 | 161 | 0 | 2701 | 512 | render_gl:2701 | 0/8/1 |
| 17 | engine_world | PhysicsWorld3d | 1,784 | 6 | 156 | 44 | 142 | 11 | 72 | engine_world:11 | 1/7/3 |
| 18 | render_gl | LwjglLayer | 1,562 | 2 | 76 | 8 | 31 | 3 | 0 | render_gl:3 | 2/0/1 |
| 19 | engine | ShaderEval | 1,371 | 2 | 116 | 31 | 22 | 177 | 223 | engine_tools:168, engine:5, engine_world:2, render_gl:2 | 0/6/0 |
| 20 | render_gl | Render3dShaders | 1,181 | 1 | 133 | 95 | 0 | 85 | 42 | render_gl:85 | 0/7/56 |
| 21 | engine_world | UiDoc | 1,144 | 1 | 103 | 13 | 0 | 17 | 54 | engine_world:17 | 2/6/1 |
| 22 | engine | CollisionShape2D | 916 | 1 | 48 | 30 | 0 | 20 | 155 | engine_world:20 | 0/20/8 |
| 23 | engine | ShaderDoc | 880 | 2 | 62 | 40 | 6 | 1743 | 2285 | engine:1081, engine_world:615, render_gl:33, engine_tools:14 | 3/8/1 |
| 24 | engine | Mesh3d | 764 | 2 | 79 | 35 | 9 | 278 | 547 | engine:154, render_gl:89, engine_tools:30, engine_world:5 | 0/3/0 |
| 25 | engine | DrawCmd | 759 | 1 | 44 | 40 | 0 | 341 | 451 | render_gl:126, engine_world:108, engine_tools:82, engine:25 | 0/7/0 |
| 26 | render_gl | GlOffscreen | 734 | 1 | 48 | 24 | 0 | 23 | 0 | render_gl:23 | 13/0/2 |
| 27 | engine_tools | DrawHash | 721 | 1 | 55 | 6 | 0 | 36 | 26 | engine_tools:36 | 0/1/0 |
| 28 | engine_tools | RenderCache | 703 | 3 | 45 | 19 | 6 | 8 | 25 | engine_tools:8 | 4/4/4 |
| 29 | engine_world | Timeline | 699 | 1 | 73 | 43 | 0 | 23 | 365 | engine_world:23 | 1/40/0 |
| 30 | engine_world | YarnCommands | 680 | 2 | 78 | 25 | 0 | 0 | 206 | - | 0/24/0 |

上位 30 モジュールで 4 層 src の 65% の行（73,463/112,979）。モジュール 1 つが 1 ファイルのものは全 259/298。

## 3. レイヤー間の依存の行列（src の参照数。def 呼び・型・case の組み立てと照合。同じモジュール内は除く）

| 使う側 ＼ 使われる側 | engine | engine_world | engine_tools | render_gl |
|---|---|---|---|---|
| engine | 3991 | 0 | 0 | 0 |
| engine_world | 3543 | 3319 | 0 | 0 |
| engine_tools | 1291 | 0 | 214 | 0 |
| render_gl | 2398 | 0 | 0 | 3897 |
| engine-test | 8011 | 0 | 0 | 0 |
| engine_world-test | 1662 | 6779 | 0 | 0 |
| engine_tools-test | 1646 | 0 | 422 | 0 |
| render_gl-test | 2520 | 0 | 0 | 3750 |

engine_web と engine_full/src/full は索引に入らないので、`Mod.` の字の出現で見積もり: engine_web → engine 221・render_gl 93・engine_world 9。engine_full/full → engine_world 147・render_gl 58・engine_tools 37・engine 25。

## 4. 外から使われない pub の def（`usages --unused`・レイヤー別）

| レイヤー | 参照 0 | テストからだけ | 同じ mod の中だけ | 計 | pub def に対する割合 |
|---|---|---|---|---|---|
| engine | 108 | 325 | 77 | 510 | 36% |
| engine_world | 203 | 767 | 120 | 1090 | 59% |
| engine_tools | 33 | 57 | 52 | 142 | 50% |
| render_gl | 56 | 177 | 155 | 388 | 24% |
| 計 | 400 | 1326 | 404 | 2130 | 41% |
宣言と実際のずれ（flix.toml の `[dependencies]` はどの層も空で、依存は .layers の mount と Makefile の約束）:
- 宣言（コメントと Makefile）は engine=依存ゼロ・render_gl/engine_world/engine_tools は engine だけ・engine_full は全部入り。実際の参照は**この通り**（上の層どうしの参照は 0・engine から上へも 0）。
- ずれ 1: engine_tools の toml は「engine の純粋パーツ（Drawable・Vec2・FontAtlas・TextLayout）だけに依存」と書くが、実際は engine へ 1,291 参照のうち Scene3d 317・ShaderEval 168 など 3D・shader の中身まで引いている。
- ずれ 2: engine_world の toml は「GameEngine・シーングラフ・土台型を再利用」だが、ShaderDoc 615・Scene3d 138 も引く（上の「契約」より広い）。
- ずれ 3（engine の中。下が上を引く）: engine/core → scene3d 5・platform 2・shader 1・render2d 1（`ProjectLoader`→`Gltf`/`GameEngine`、`DrawCmd`→`ShaderDoc`/`MultiMesh2d`）。engine/platform → scene3d 7・shader 1（`Platform`→`Scene3d`）。engine/scene3d ↔ engine/shader は相互（scene3d→shader 83・shader→scene3d 28。`ShaderGen`→`ScreenEffects3d` 20）。
- 宣言しているのに使っていない依存: 無し。engine_tools の mvn 依存（lwjgl・stb）は src の参照では確かめていない。
- engine_core / engine_ecs / render_core: .flix が 0 本（artifact・lib の殻）。

engine の中（フォルダ別）:
| 区画 | ファイル | 行 | def | pub |
|---|---|---|---|---|
| core | 36 | 4,186 | 439 | 293 |
| platform | 11 | 1,502 | 76 | 56 |
| render2d | 20 | 1,922 | 208 | 167 |
| physics2d | 1 | 916 | 48 | 30 |
| scene3d | 63 | 12,073 | 1,293 | 657 |
| shader | 24 | 8,091 | 748 | 198 |

## 5. 1 つのモジュールが複数の役を抱えていそうな所（候補）

- **engine の 70% が 3D と shader**: scene3d+shader は 20,164 行/engine 28,690 行（def 2,041/2,812）。2D の契約側（core+platform+render2d+physics2d）は 8,526 行。engine のうち「engine 内の他モジュールから使われない」34 モジュール（10,964 行）は、使い手が上の層 1〜3 つ（ShaderJson 3,657 行は engine_tools 5・render_gl 2 参照だけ。LightModel3d 2,312 行は render_gl 41・engine_tools 10。CollisionShape2D 916 行は engine_world だけ）。
- **render_gl Render3d**: 17,287 行/71 ファイル/def 1,666（4 層の src の 15%・モジュール 1 つで最大。次は App 7,454）。中身は ScenePlan・SceneList・StaticRows（何を描くか＝計画）、WebGpuRenderer・WebGpuMaterials・WebGpuShadows（WebGPU の描き手。ファイル名だけで 4,258 行）、GL の行（1,210 行）、シェーダ文字列（Render3dShaders 1,181 行）、Uniforms・Material・Shadow。ファイル名で WebGPU を含む行は render_gl 全体で 7,841 行、GL/Lwjgl は 4,695 行。外から使うモジュール（外参照 226）に対し test からの参照 2,010。
- **render_gl が WebGPU を抱えている**: engine_web が render_gl の `RenderAsset`（32）・`RenderPaint`（26）・`Render3d`（13）・`Scene3dRenderer`（6）を引く（計 93）。名前は GL だがブラウザの描き手も同じ層の WebGPU 部分を使う。
- **engine_world App**: 7,454 行/def 687/21 ファイル。直下 119・Internal 416・RemoteDebug 85・Headless 68・HitchDetector 35・DevTools 19・GameRegistry 10。ゲームループと、開発用の道具（RemoteDebug・DevTools・HitchDetector）、画面なし実行（Headless）が同居。外から使われない pub は 195（App だけで 45/120/30）。
- **engine_world は 2D と 3D の両方**: 3D 系（CharacterBody3d・Collider3d・PhysicsWorld3d・RigidBody3d・Water3d・Shadow・Scene3dCheck）7 モジュール 2,921 行、2D 系 7 モジュール 2,446 行。
- **engine_tools の SoftRaster と SoftRaster3d**: 2D 2,318 行・3D 2,438 行・3D の灯り（SoftRaster3dLight）ほか。3D 系の 3 モジュールが 3,160 行で engine_tools の 33%。SoftRaster3d の外参照は 15 のみ。
- 同じ層で小さく独立した塊: engine_world の PostStack（1,990 行・外参照 21）・PhysicsWorld2d（1,966 行・外参照 27）・PhysicsWorld3d（1,784 行・外参照 11）は、行は大きいが使い手が少ない。

使われていないモジュール（索引内の参照も test の参照も 0）: 17 モジュール 1,295 行（engine: Anchor・EngineSentinel・JoyoKanji・AudioStreamPlayer・Polygon・SpriteFrames／engine_tools: ReferenceDiff・RenderLint・RenderService／engine_world: GameLogger・RandomUtil・SaveManager・Sway・Terrain・UiBinding・Viewport／render_gl: WebGpuWindow）。ゲーム・テンプレートが呼ぶ物は含みうる（要確認）。

## 6. スコープの印の案

宣言 1 つ（def 10,517＋型 1,633＝12,150）につける印:

| 印 | 付け方 | 機械で付くか |
|---|---|---|
| layer | 宣言のファイルのパス（engine / engine_world / engine_tools / render_gl。engine_web・full は別枠） | 100% |
| area | engine だけはフォルダ（core・platform・render2d・physics2d・scene3d・shader）。他の 3 層は src が平らなので無い | engine の 2,812 def のみ。他は 0% |
| src / test | パス | 100% |
| internal | 宣言名の mod の道に `Internal` を含む（def の 26%＝2,740 def） | 100% |
| pub | 宣言行の `pub`（def の 49%＝5,153） | 100% |
| 公開 API | pub かつ Internal でない（5,153−1,081＝4,072 def） | 100% |
| 分野 | docs/modules/*.md（14 分野）にモジュール名が載っているか | 240/298 モジュール（80%）。残り 58 は載っていない |
| 計算（純粋）か 効果あり | 公開 API の def の見出しに `\ <effect>` か IO があるか。pure 3,066（75%）・effect 1,004（25%）。モジュール別は pure≥90% が 177 モジュール（2,229 def）・effect≥90% が 30（112 def）・混ざりが 80（1,729 def＝42%） | def の 58% は機械で見当がつく。42% は人が決める |
| 高級機能 か 計算（意味） | 純粋かどうかとは別の意味づけ（例: `Render.scene3d` は純粋だが高級機能）。純粋の印は目安にとどまる | 人が付ける。モジュールで付ければ 298（def 全体なら 12,150）個から決められる |

見積もり: layer・src/test・internal・pub は 100% 機械、分野の印も既存の docs でおよそ 8 割が引ける。人が付けないと決まらないのは「計算か高級機能か」の意味で、モジュール単位なら 298（うち純粋度で目安のつくのが 207 モジュール＝69%）で付けるのが現実的。宣言ごとでは 12,150 なので、モジュール単位の印を宣言へ引き継ぐ形が妥当。

### 検索を絞れたら何が良くなるか（材料）
- 今の `search` は名前の一部だけ・30 件で切れる。例: `Scene3d` は 223 件（engine の Scene3d・engine_world の Render.scene3d・render_gl の Render3d の case が混ざる）。`--layer render_gl --no-internal --pub` のような絞りで、Internal 26%・test 側・別層の同名を落とせる。
- 外から使われない pub が 2,130（pub の 41%）。`--pub` を既定にしても 59% しか残らず、公開 API の表面は 4,072 def。api-digest の 4 層分（engine 1,365・engine_world 1,926・engine_tools 247・engine_full 23）と合わせて、絞りの切り口が既にある。
- 「計算 だけ」で引ければ、engine_world の 1,319 の pure def と engine の 990 の pure def が先に出る（効果ありは 25%）。


## 7. 所見: 分ける・統合する候補（最大 5・決めつけない）

1. **候補: engine を「契約（core・platform・render2d・physics2d＝8,526 行）」と「3D・shader（20,164 行＝70%）」に分ける**。根拠: 3D・shader の 34 モジュール（10,964 行）は engine 内の他モジュールから使われず、使い手は上の層だけ。engine は「依存ゼロの契約層」と宣言しているが、実体の 7 割は上の層のための 3D・shader の語彙。engine 内で下が上を引く参照も 17 件あり（core→scene3d 5 ほか）、scene3d↔shader は相互参照（83＋28）なので分けるなら 2 つ一緒に動かす。
2. **候補: render_gl から WebGPU の描き手を別レイヤーへ出す（名前も GL ではなくなる）**。根拠: ファイル名に WebGpu を持つ行が 7,841 行で GL/Lwjgl の 4,695 行より多く、engine_web は render_gl の RenderAsset・RenderPaint・Render3d を 93 回引く（ブラウザの描き手が「GL の層」に依存している）。render_gl→engine_world・engine_tools の参照は 0 なので境目は単純。
3. **候補: Render3d（17,287 行・71 ファイル・def 1,666）を計画（ScenePlan・SceneList・StaticRows）・WebGPU・GL・シェーダ文字列に分ける**。根拠: 4 層の src の 15% を 1 つのモジュール名が占め、外から参照する他モジュールは 226 回なのに test からは 2,010 回。外から使われない pub が 159。候補 2 と同時にやると 1 回の移動で済む。
4. **候補: engine_world の App から開発道具（RemoteDebug 85・DevTools 19・HitchDetector 35・Headless 68 の def）を分ける**。根拠: App は 7,454 行・def 687 で engine_world 内 2 位。外から使われない pub が 195 と全モジュール中で最大級（参照 0 が 45）。ゲームループ本体（直下 119＋Internal 416）と開発用の道具が同居している。engine_world 全体の 3D 系 7 モジュール（2,921 行）も 2D と別にする余地（候補としてのみ）。
5. **統合・整理の候補: 空の殻 3 つ（engine_core・engine_ecs・render_core）を消す／索引の外に出た engine_web・engine_full/full の扱いをそろえる／使い手の無い 17 モジュール（1,295 行）を点検する**。根拠: 3 つは .flix が 0 本。engine_web は索引を作れず、全体の `usages` が使えない。engine_tools は 4 層の中で参照されない末端（上の層から 0 参照）で 46 ファイル・9,492 行・21 モジュール＝規模は小さいが、依存の向き（engine だけ）が守られているので統合は急がない。

注: 17 モジュール・外から使われない pub 2,130 は、ゲーム・テンプレート・bench を使い手に数えていない可能性が高い（要確認）。engine の拡張・移動は実施していない。
