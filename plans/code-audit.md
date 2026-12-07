# 今の作りの洗い出し（12-06・main 4436b7a28）

元の 3 本: [重複](code-audit.dup.md)・[拡張しづらい所](code-audit.ext.md)・[性能](code-audit.perf.md)。根拠の数とコマンドは元の表にある。
親が確かめた数: `make sync-layers` 単体 6〜7 s（2 回）・`ShaderGen.fieldExpr` 219 行・bench/hd2d_town と hd2d-starter の FollowTrail.flix は中身が同じ。

並びは「効き目 ÷ 手間」の順（安くて効く物が上）。種類: 重＝重複・拡＝拡張しづらい・速＝性能・穴＝決まりの穴。

| 済 | 順 | 種類 | 場所 | 何が悪いか | 手間 | 効き目 |
|---|---|---|---|---|---|---|
| ✅ | 1 | 速 | Makefile `sync-layers`・bin/link-tree.sh | 変わっていなくても毎回 `.layers/` を消して張り直す | 1〜2 h | 層のテスト 1 回ごとに約 6.5 s 減（engine_tools 13→7 s・engine_world 19→12 s） |
| ✅（06a3ed60b で済み・19.1 s → 7.3 s） | 2 | 速 | render_gl の遅いテスト 4 本（GLSL 全版を各自で組み直す）・TestFrameAllocBits 1 本 | 4 本で実行 27 s のうち 19 s | 2.5〜3.5 h | test-render_gl 43→28〜33 s（見込み）・test-engine 約 1.5 s 減 |
| ✅ | 3 | 拡 | `Render.Item` の match 131 か所（うち「その他」の腕 119） | 描く物の種類を足してもコンパイルが止まらず、静かに描かれない | 6〜10 h | 種類の追加が型で止まる。Render.flix（1200 行）も分ける |
| 外す（hd2d は別リポジトリへ） | 4 | 重 | bench/hd2d_town と templates/hd2d-starter | 写しのまま育って別れた（共通約 1,000 行） | 3〜4 h | 約 1,000 行減・直す所が 1 か所に |
| △（AtomicFile だけ。ProcessEnv は置ける package が無く残す） | 5 | 穴 | engine の ProcessEnv・AtomicFile | 契約層（型と純粋関数）の lint に例外を足した | 案 A 2 h・案 B 3〜4 h | 例外が消える |
| ✅（engine_world の 7 か所。engine 層の 3 か所は DocJson を呼べず残す） | 6 | 重 | 「読む→無ければ既定／壊れていれば知らせて既定」の手書き 4＋7 か所 | 知らせ方がばらばら | 2 h | 約 50 行減・1 か所に |
| ✅（bayer4 は負の座標で値が変わるので残す） | 7 | 重 | 小物（clamp01 6・整数 clamp 3 で引数順が違う・pi 4・ハッシュ混ぜ 4・bayer4 2・escape 2・bench-common の写し漏れ 2・docs/performance.md §7 の古い記述） | 写しと食い違い | 3〜4 h | 約 100 行減・引数順の食い違いが消える |
| ✅（12-07・JsonCodec を core へ・16 本寄せ） | 8 | 重 | JSON の取り出し小関数 56 本・244 行（engine 層は DocJson を呼べない） | 層ごと・Doc ごとに自前 | 4〜6 h（engine/core に口＝**engine 拡張の相談**） | 約 120 行減・エラー文がそろう |
| △（12 組 → 11 組） | 9 | 拡 | L6 別の役の Internal 12 組（Wind・ScreenInputs・Baked・ScreenEffects3d） | Internal の形を変えられない | 4〜8 h | Scene3d の内部を直せる |
| ✅（catch-all 0・印 0） | 10 | 拡 | 画面の効果・pass の種類の match（ScreenPassKind 9・ScenePassSpec 13） | 「その他」の腕で受けて止まらない | 7〜11 h | 足す時の見落としが消える |
| ✅（layers #5） | 11 | 拡 | effect の逆向き scene→platform（Gltf・Model3d が ProjectLoader を呼ぶ） | 純粋なはずの scene が読み込みを呼ぶ | 4〜6 h | scene が純粋に・テストが速く |
| △（6 本消し 409→404。12-07 の 9a449073b でさらに 66 本消し、凍結の unusedPub 369→299・ゲームが使う道具の 11 Mod は publicApi へ。続きは pub の 3 観点の調べ plans/pub-review-{merge,auto,naming}.md） | 12 | 拡 | 使われない pub 409 本のうち 3 塊（Offscreen/Window 約 40・App 43・数学の口 約 33） | 使われない口と混ざって迷う | 3 塊で 3〜5 h（全部なら 8〜15 h） | 迷いが減る。数学の口は公開 API として残す案 |
|  | 13 | 重 | テンプレートの E2e.flix 6 本が同じ 15 行 | 新しいテンプレの写し貼り | 2 h（`Flow.Cli` に口＝**engine 拡張の相談**） | 約 60 行減 |
|  | 14 | 拡 | 逆向き `renderer:plan → gl` 134 件 | 計画の側が GL 専用の部品を呼ぶ。GL と WebGPU の差し替えの邪魔 | 10〜20 h | backend を分けられる・足すのが現実的に |
|  | 15 | 拡 | `ShaderDoc.Field`（45 種類）＋ shader 周りの長い関数 9 本（fieldExpr 219 行） | 式を 1 つ足すと 5 ファイル 12 か所。Eq・Hash が手書き | 14〜22 h | 足す手順が「型が止める所だけ」に |
|  | 16 | 拡 | `Scene3d.MaterialFields`（25 欄のフラグ） | 欄を 1 つ足すと 10 か所前後 | 6〜10 h | 材質の項目追加が 1 型の中で済む |
|  | 17 | 重 | 頂点シェーダーを GLSL・WGSL の文字列で 2 本（359 行） | fragment と光は AST 1 本なのに頂点だけ手書き | 8〜12 h（絵に触る） | 2 言語の食い違いが構造上消える |
|  | 18 | 拡 | 光の種類（LightModel3d） | 新しい光（面・線）は 6 層を直す | 12〜20 h | 面光源を足せるように。要る時まで待ってよい |
|  | — | 速 | 区画 LOD の L1（ゲーム側の LOD を engine の LodGroup へ） | 段 E の残り avg +0.13 ms の大半 | plans/cell-lod-engine.md | 計画どおり。上の表と並べて順を決める |

## 直さない（調べて外れた物）
- GL と WebGPU の「同じ仕事を 2 回書いている」疑い: 計画・表・BuildSteps・RenderList は共有済み。残る重なりは骨組みの 40〜60 行ずつで、寄せ得が小さい。問題は二重書きより 14 行目の依存の向き。
- 遊んでいる時・起動に engine の穴は出なかった（crowd2d 10,000 体 p50 12.3 ms・sprite 20,000 個 13.2 ms・scene3d 12,000 個は staticGroup の案内で済む・rpg 1500 fps）。起動 12〜13 s の内訳は未測。
- 型検査に大物は無い（`--top` で 100 ms 超は 6 本だけ）。

## 良い手本
Scene3dCmd は `Scene3d.scene` の 1 か所で組む。GameEngine.Key の match は 1 か所。光の式は LightModel3d の木 1 本から GLSL・WGSL・CPU を作る。DocSpec で欄は 1 か所。
