# web3d_stress: retro3d だけが守っていたブラウザ版の検査を bench へ（templates-out §2 行 8・段 4）

12-08 調べ担当の下書き（読むだけ・未実装・未実測）。

## 1. 分かった事
- 検査はどれも ゲーム名を持たない。`make web-load-check` は `WEB_LOAD_GAMES` の各フォルダを `bin/fge export-web` して webgpu・webgl2・preloadahead の頁・web-startup（押す前・すぐ押す・tapfirst）・web-size・shader-tree・shader-expr・telemetry-tree を流すだけ（Makefile:511-557）。bin/web-budget-check.sh・web-startup-check.sh・go/cmd_webstartup.go に retro3d の名前は無い。bench/<名前> も export-web に渡せる（bench-web-export が同じ）。
- retro3d だけが通していた物は、書き出しの入力（glb・web.deferred・shader-variants.json）と、その glb を engine のどの口で読むか（= TeaVM が見る到達範囲）。
- **足す glb は 0 MB で済む**。bench/scene3d/assets の 6 本（entrance 291 KB・props_a 739 KB・props_b 858 KB・teacher_woman 180 KB・deferred/girl_student 183 KB・deferred/upper_a 2.65 MB）を glTF の JSON で数えた: doubleSided は全材質・alphaMode MASK（cutout）は props_a 2・props_b 2・upper_a 3・skins は teacher_woman と girl_student に各 1。つまり skinned・cutout・doubleSided が全部そろう。BLEND と normalMap は無い（retro3d の記録にも normalMap は無く blend は false 3 つだけ）。
- bench/scene3d には既にブラウザ版がある（web/WebMain.flix・project.json の web.deferred=assets/deferred/*.glb・query の `first=glb&deferred=1&fge=deferred:all`・`first=skin`・`psx=full`・web/shader-variants.json の variants に ""・+ps・+psx）。**だが門に入っていない**: web-load-check も web-startup も query 無しの頁（部屋だけ）を開く。記録の materialShapes も 2 つだけ（skinned・cutout・doubleSided が 0）なので、glb を読むとシェーダーの記録の漏れになる。

## 2. 的の中身（案 A・おすすめ）: bench/web3d_stress を薄く新設
query 無しの既定の頁だけで、retro3d が通っていた道を一通り踏む小さな場面（Flix 約 200〜300 行・scene3d の glbJob・deferredGlbJob・First の skin の部分を手本にして書く）。
1. 起動の束: assets/entrance.glb を App の起動で読む（起動の glb の上限越え 0 を web-startup が見る・Worker で解く道）。
2. web.deferred: assets/deferred/{props_a,upper_a,girl_student}.glb（project.json の web.deferred）。押してから取り、props_a を 120 コマ目ではなく数コマ目に載せ、upper_a は Controls.loadGate 相当（届くまで前の場面で待つ）で載せる。
3. 骨つき: girl_student（deferred）と teacher_woman（起動側）を 1 体ずつ動かす（skinned）。
4. 材質の変種: 上の glb の cutout・doubleSided に `+psx`（PsxLook）を掛けた絵。影つきの灯り（太陽の影＋点か spot）。
5. web/shader-variants.json は web3d_stress 自身の記録を取り直す（retro3d の TestShaderVariants と同じ作り: 場面が使う材質の形を test が書く）。test/TestShaderVariants.flix を 1 本持ち、記録の漏れを `flix test` で止める（gates.json の `"test": true`）。
- assets は **../scene3d/assets への相対 symlink**（scene3d が deferred/props_a.glb で既にやっている形）。engine リポに足す量は 0 MB（コードと json で約 20 KB）。symlink が嫌なら glb の写しは entrance・teacher_woman・girl_student の 3 本 約 650 KB（upper_a 2.65 MB を除く案: deferred の大きい束は props_a 739 KB で代え、upper_a は symlink のまま）。
- 別案 B: scene3d の WebMain に `scene=stress` を足して門が query 付きの頁を開く。足す MB は 0・新設も無いが、web-startup が query を渡せず（--dev の語だけ）既定の頁を踏むので「押す前」の起動検査が通らない・scene3d の gl-capture 基準と記録を共有して絵が動くおそれ → 非推奨。

## 3. 各検査の移し方
| retro3d で守っていた物 | web3d_stress での受け方 |
|---|---|
| glb の材質の変種（skinned・cutout・doubleSided）と +psx の記録 | 的の web/shader-variants.json（2. の 5）＋ TestShaderVariants |
| web.deferred（押してから取る・Worker で解く） | project.json の web.deferred。web-load-check の `--dev` に `deferred:all` を足して撮る絵を決まりにする（gl-capture-check の行 461 と同じ旗） |
| Controls.loadGate（届くまで前の場面で待つ） | 的に同じ待ちを 1 か所（upper_a）。Controls は game 側の物なので engine の口（Resources／App の gate）で書く。口が無ければ「待たせる」部分は届かない物へ（4 節） |
| 大きい束の起動予算（bin/web-budget-check.sh の 遊べるまで ○秒/予算） | 起動の束が entrance 0.29 MB だけだと retro3d（floor1 1.14 MB＋entrance＋props_1f_near）より軽く、予算の近さは見られない。**案: 起動の束へ props_a＋props_b（計 1.6 MB）も入れる**と retro3d の 1 階と同じ桁。予算は知らせるだけ（WEB_BUDGET_STRICT で止まる）なので門の意味は小さい |
| wasm の大きさ・TeaVM に無いメソッドで落ちる検出の幅（retro3d 1,720,575） | 検出の幅は「engine のどの口を呼ぶか」で決まる。Gltf・skin・Psx・PostStack・影・点灯り・deferred を呼べば game-starter-3d（1,570,300）より広い。大きさは初回に書き出して testdata/web-size.tsv に web3d_stress を足す（初回の値が基準・3% の門） |
| 人物・小物の glb の経路 | teacher_woman・girl_student・props_a が同じ経路（decode → 描く）を通す |
| preloadahead が画素を動かさない | web-load-check のまま（旗なしと同じ画素）。glb の読み込みの完了が絵に混ざらないよう deferred:all で届くまで待つ |

## 4. 届かない物（retro3d を消すと失う）
- 音（足音・風の音・BGM の読み込みと Audio の wasm 側）: retro3d は sounds を持つ。web3d_stress に 1 本の短い wav を足せば足りる（~50 KB）が、案 A の最小には入れていない。要るなら +1 本。
- retro3d 固有の game 側コード（school の世界・Controls の NPC 会話・Doc の読み込み）が引く engine の口の細かい到達範囲。幅は web3d_stress が呼ぶ口の一覧に依る（書き出し後に wasm の engine の関数名を数えて retro3d の 3,630 と比べる。stage1 の洗い出しの道具が使える）。
- 28 MB の全束での遊べるまでの実測（2〜3 階 2.65 MB・school_floor1〜3 の 1.2 MB 級の床）。的は最大でも upper_a 2.65 MB。
- 日本語フォント・テクスチャの重い ui。

## 5. 門・Makefile の替え方
- Makefile:511 `WEB_LOAD_GAMES ?= templates/game-starter-3d bench/web3d_stress`。撮る旗は game ごとに違う（`deferred:all` が要る）ので、`WEB_LOAD_DEV_web3d_stress := deferred:all` のような変数を 1 つ足し、行 525・537 の `dev=capture:N` に付ける（旗は game-starter-3d は空）。
- web-size.tsv に `web3d_stress	<初回の値>` を足し（retro3d の行は消す時に一緒に）、make web-size-update WEB_LOAD_GAMES=bench/web3d_stress で取る。
- gates.json: bench/web3d_stress の項目を新設（`"dir": "bench/web3d_stress/", "reads": {prefixes: bench/scene3d/assets/}, "test": true, "gates": ["web-load-check"]`）・行 98 の engine_full の feeds へ追加・行 101（retro3d の項目）は段 6 で消す。行 47 の test-retro3d-horror-starter も同じ時に。行 53 の lint:template-rules・Makefile:493 のコメント・testdata/agent-eval/engine-repo.json:113 の言い方を直す。
- web-load-check は affected で引かれる。web3d_stress が scene3d/assets を reads に持てば、glb を直した時にも走る。

## 6. 見積もり（実時間・直近の実績から）
- 的の場面と project.json・flix.toml・lib の写し 1.5 h／記録＋TestShaderVariants 0.5 h／Makefile・gates・web-size 0.5 h／書き出し（TeaVM 約 1 分 15 秒 × 数回）と落ちた所の直し 1〜2 h。合計 **3.5〜4.5 h**（音を足すと +0.5 h）。
- 実測が要る所（未確認）: ① web-capture の URL に query が付くか（案 A は要らない・案 B は要る）② 記録に skinned の形が入る場面の作りで shader-bake が通るか ③ web3d_stress の wasm が 1.57 MB より大きくなるか（戻り値次第で幅の主張を直す）。

## 7. 人に決めてほしい事（おすすめを先に）
1. **案 A（薄い新設 bench/web3d_stress・glb は scene3d への symlink・足す 0 MB）で進める** ／ 案 B ／ 的を作らず retro3d の穴を受け入れる。
2. 起動の束に props_a＋props_b（1.6 MB）も入れて retro3d の 1 階と同じ桁にする（おすすめ: 入れる。予算は知らせるだけなので軽い）。
3. 音 1 本を足す（おすすめ: 足す・約 50 KB）。
4. symlink でなく glb を写す場合の量: 3 本 約 650 KB（おすすめ: symlink）。
