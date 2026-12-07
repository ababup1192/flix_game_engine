# scope-guide 第 2 レビュー（opus・読むだけ・第 3 版が対象）

## 点数: 81 / 100

第 1 レビューの必ず直す 5 点は全部直っている。scope を 4＋core に減らし名前を topics にそろえたこと、go の測りを門に上げたこと、検査を plannedOrigin の凍結にそろえたことで、作る量と迷いが減った。
残りは「topics をどこから読むか」と「測りの前後をそろえる」の 2 つで、どちらも書き足しで済む。実装へ進んでよいが、下の 3 点は S0 の前に計画へ書く。

## 1. 第 1 レビューの必ず直す 5 点

| # | 指摘 | 第 3 版 | 判定 |
|---|---|---|---|
| 1 | topics=all で効き目 0 | §3.5・§5.3・§8 問い 1 に入った。測りは topics を具体にした作業場のコピーで流す | 直った（ただし §3 の 2 を参照） |
| 2 | 常に開く scope を表 1 つで | §2.1 の表（core＝常に開く）。§7 の数（core 約 2,325＋3d 約 780＋tools 197＋2d-pixel 74＋web 30 ≒ 3,406）と 2d-pixel 70%・3d 9% 減が合う | 直った |
| 3 | 置き場の規則の誤り | §2.2 に render2d の 7 ファイル・scene3d の 4 ファイル・engine_world の 14 Mod | 直った。索引で抜き取り（下） |
| 4 | go の測りを門に | §5.1・§6 の「門」行。止まる分岐も書いた | 直った（閾値の細部は §3 の 4） |
| 5 | §2.4 と §10.2 の検査 | 今日から効くのは plannedOrigin の凍結（Flow→Yarn 1 件）と宣言の検査、と両方の節でそろった | 直った |

置き場の抜き取り（`build/refactor/spans-resolved.decl.tsv`・全宣言の数）:
- scene3d: Hit 15・Vec3 12・Mat4 23・Quat 6（計 56）— 計画と一致。
- render2d: InputEvent 1・AudioStreamPlayer 9・Splash 17・BootFont 13・Transform 13・Visual 8・CanvasLayer 1（計 62）— 一致。
- engine_world: Light 25・Material 40・Shadow 29・Mirror 3・Daylight 18・Terrain 11・CameraRig 19・Viewport 4・Persp 18・Depth 1・WallFaces 6・Scatter 6 — 一致。
- ずれ: **`Physics` という Mod は digest に無い**（Physics2D・PhysicsWorld2d・PhysicsWorld3d・PhysicsMaterial と App/Internal/Physics 15 宣言）。名前で 2D/3D が分かれるので例外は要らない見込み。**Water3d は索引で 5 宣言**（29 ではない）で、名前の末尾 `3d` の規則で決まる。どちらも例外の数（25〜35）を少し下げる方向で、計画は崩れない。
- digest に載るのは engine・engine_world・engine_tools・engine_full の 4 つだけ（render_gl・engine_web は載らない）。§2.1 の `web` の「engine_web」は api の絞りには出てこない（害は無い）。

## 2. 良い所
- origin と scope の 2 欄・絞りは origin=engine だけ・名指しは通す、の形はプラグインが来ても書き直しが要らない。
- 「迷いの 10 題は scope では減らない・legacy と Mod まとめで効かせる」と自分で書いており、見込みが正直。本数でなく上位 8 件の中身で判断する、も正しい。
- 門で止まった時の逃げ道（legacy＋Mod まとめ）がある。

## 3. 仕様漏れ・矛盾

1. **topics の読み方が早見表と違う（実装前に直す）**。§3.1 は「ProjectTopics → 無ければ AGENTS.md の `topics=` → 無ければ絞らない」。でも今の分野は `agentdocs.Choose`（`chooseTopics`）が決めていて、project.json に topics が無ければ `Detect`（素材の目印）で決め、描き方の目印が無ければ全部、になる。guide だけ別の規則にすると、AGENTS.md の早見表と guide の範囲が食い違う。**`agentdocs.Choose(game, engine)` の `Choice`（All・Topics）をそのまま使う**と書き直す。S2 の「topics を読む口を 1 つ公開」は不要（Choose は公開済み）。go のテストの 3 つの場合（無い・all・engine の根）も Choose の 3 つの Source（project.json・自動の判定・目印が無いので全部）に合わせる。
2. **topics と scope の名前は 1 対 1 ではない（実装前に直す）**。topics に書ける名前は `3d・3d-perf・2d-pixel・2d-smooth・novel・web・web-publish・tools`（`agentdocs.Names`）。`3d-perf` だけ・`web-publish` だけを書いたゲームでは 3d・web の scope が開かない。「対応表は要らない」は言い過ぎで、**「3d-perf は 3d を開く・web-publish は web を開く・2d-smooth と novel は何も開かない」の 4 行**を scopes.json に置くか、計算関数に書く。プラグインの `uses` は scope 名だけを書く、と分ければ「scope 名を変えると壊れる」問題は起きない。
3. **測りの前後をそろえる（実装前に直す）**。topics を `["3d"]` などへ変えると、(a) `make sync-agents` で AGENTS.md の早見表が小さくなり、(b) agent-eval の `gameTopics` がお題を飛ばす。どちらも scope と関係なく token・点・題数を動かす。§5.3 に「**前も後も topics を変えた同じ作業場のコピーで流し、違いは guide の bin（scopes.json の有無）だけ**」と書く。topics を変えた効き目と scope の効き目を混ぜない。
4. 門の閾値: 「20 問の 3 割で上位 8 件に範囲外」は、20 問の組み方で結果が決まる。迷いの 10 題（scope では減らないと計画自身が言う）が入るなら、残りの 10 問がほぼ全部当たらないと 3 割に届かない。**問いの組を測る前に plans に書いて固定し、どのゲーム設定（2d-pixel・3d）で数えるかも書く**。期待の語の順位も「下がった問いが 0 本」を条件に足す。
5. 門で止まった時の見積もりが 2 か所で違う: §5.1 は「legacy の沈めと Mod まとめで約 1 日」、§6 は「S0＋門＋S3 で約 1.25 日」（Mod まとめは S2 の中）。止まった時の段を「S0（足場のうち scopes 無しで要る物）＋門＋S3＋Mod まとめ」と 1 つに書く。
6. Mod まとめは engine の根を含む全員の guide の出し方を変える。recall の床（`testdata/recall/floor.json`）は当たりの順位で数えているはずなので、まとめた時に床の数え方が変わらないかを S2 のテストに足す。
7. 「Mod 単位」（人の決定 ①）に対し、`Render.scene3d` などの宣言名の例外（20 本以内）は少し外れる。害は無いが、notes に「宣言単位の例外は Render だけ」と決定の補足として書いておく。
8. 小さい物: §9 が §10 の後ろにある。tools の scope は topics にほぼ書かれない（OnRequest）ので、ゲームのテストで HeadlessRender などを使う時は常に範囲外になる。範囲外の 1 行で見えるので害は小さいが、門の問いに 1 本入れて確かめる。

## 4. 作業量
- S0 0.75・門 0.25・S1 0.75・S2 1.25・S3 0.25・S4 0.25 で計 3.25 日は妥当。上の 1〜3 を足しても増えない（Choose を使う分、S2 は少し減る）。
- S0 の plannedOrigin・requires の検査は門の結果に関わらず残る物なので、門の前に作っても無駄にならない。逆に scope の割り当て（draft）は門に要る最小だけにし、例外の決め込みは S1 へ残す、で今の段の並びのままでよい。

## 5. 人の決定（12-07）を決まった物として見た所

問い 2 つは人が推しどおりに決めた（テンプレの topics は 2D `["2d-pixel"]`・3D `["3d"]`／UiDialog・UiTypewriter は templates の使い手を数えてから）。点はこの決定を前提に付けた。決定に沿って計画へ書き足す事:

- **topics の決定（案 a）**: game-starter（2D）の assets には `mygame.sprite.json`（2d-pixel）と `mygame.shader.json`（2d-smooth）が両方あるので、smooth で作る人は `make new-game TOPICS=2d-smooth`（`fge new --topics`。`scaffold`・`newgame` が `WithTopics` で書き換える既にある口）で産む、と S4 の文書（agents-pack・migration）に 1 行書く。
- テンプレの topics を変えると `make sync-agents` でテンプレの AGENTS.md と `--check-manifest` の門（頭 32 KiB）が動き、agent-eval の `gameTopics` がお題を飛ばす。テンプレ本体を変える作業は S4 に入れ、§5.3 の測りの「前」もこの topics で流す（§3 の 3）。
- Studio の NewGame は凍結中で前の並びのまま産む。Studio から産んだゲームは topics が all のままになりうる、と notes に 1 行残す。
- 補足: Detect は雛形の残り（`starterResidue`）を目印に数えないので、topics の行を消すだけの案では産みたてのゲームは「目印が無いので全部」になり効かなかった。案 a の決定は妥当。
- **UiDialog・UiTypewriter**: 今回の段は何も移さないので、今の段で効くのは plannedOrigin（凍結の対象）に入れるかだけ。数え終わるまでは入れない、と §10.3 に書く。数えるのは game-starter 2D・3D だけ（ほかのテンプレは直さない決まり。rpg・novel 系の使い手はそのまま talk の使い手になる）。数える段は S0 の前（§10.2 のとおり）で、`cd templates/<名前> && ../../bin/fge refactor usages UiDialog` の形。

## 実装前に直す点（80 点以上なので必須ではないが、S0 の前に書き足す）
1. topics は `agentdocs.Choose` の結果を使う（§3.1・S2・go のテスト）。
2. topics→scope の 4 行（3d-perf→3d・web-publish→web・2d-smooth/novel→なし）。
3. 測りの前後は topics を変えた同じコピーで、違いは guide だけ（§5.3）。門の 20 問は測る前に固定する。
