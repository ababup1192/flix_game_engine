# 形を JSON で書いて Blender で組む道具 `bin/fge shape`（計画 第 2 版・2026-12-04）

前版はレビューで 70 点。直した所: 灯りの印を engine の今の口（`MK_`・`nodesWithPrefix`・alpha の BLEND）に合わせた・例外を forbid.local.json の exempt へ・組み直しをハッシュで見て precommit で止める・`--expand` と既定値の持ち主と検査の置き場所・H1 を 1 本にまとめ済んだ印を付けた・台本と Blender がゲームへ届く道。

元の試し: `~/Documents/flix_ge_workspace/shape_data_spike/`（RESULT.md・tools/build.py 今 1,459 行・spec/*.md・tasks/）。

## 1. なぜ

- エンジンの比べで、4 本の作り手（1 回戦・2 回戦の Flix・Godot・Unity）が同じ 10 個ほどの道具を毎回一から書いた（回転体・道に沿う管・たわむ綱・並べる・ばらまく・高さの格子・当たりの箱など）。
- Flix_GE の 2 回戦は形の部分で Blender の Python 約 1,000 行（1 関数 177 行・`except ValueError: pass`）。1 回戦は 2,405 行（1 関数 245 行）。ゲーム本体の Flix がきれいでも、ここで崩れた（project_clean_code_lifeline）。
- 方針: 見た目・形・調整値は JSON へ、ゲームの担当はデータだけを書く。if・ループ・代入を JSON に足さない。

## 2. 作る物

```
ゲームの assets/shapes/*.shape.json（中くらい・小物の部品＋細かい部品）
      ↓ bin/fge shape …… Go が schema で既定値を埋めて検査（誤りは parts[3].radius のように場所付き。その部品だけ飛ばし残りを組む）
      ↓ bin/fge に埋め込んだ組み立て台本（Python 1 本・固定）を Blender で画面なしに流す（既定値を埋めた JSON を渡す）
   assets/models/<名前>.glb ＋ <名前>.col.glb（当たり）＋ <名前>.lights.json（灯りがある時）
   ＋ build/shapes/<名前>.png（4 方向の確かめの絵）＋ build/shapes/<名前>.report.json
```

- **JSON から Python を生成しない。** 固定の台本が JSON をデータとして読む。
- 部品の粒は 4 つ:
  - 主（建物・自然）: 中くらい（`tower` `roof` `arch_window` `plank_deck` `post_row` `rope` `tree` `rock` `heightfield`）
  - 主（小物・機械）: 中くらい。9 節の試しで建物・自然の部品がどのお題でも使われなかったので足す段。H1 で作る（`gear`・巻く道 `belt`・凹み `recess`・道に沿って断面を変える `sweep_profile`。名前は H1 で schema に書く時に決める）
  - 逃げ道: 細かい（`box` `cylinder` `sphere` `torus` `lathe` `extrude` `sweep` `loft` `quad` `group`）を中に混ぜる
  - 見本: 大きい（洋館・桟橋を丸ごと）は engine に持たせず、docs かテンプレートに中くらいの部品で書いた JSON で置く。担当は写して直す
- `bin/fge shape --expand <部品の場所>` は **中くらいの部品 1 つを細かい部品へ開く逃げ道**（中くらいの形では足りない所だけ手で直すため）。大きい部品は engine に無いので開く物が無い。
  - 開くのは **Blender を起こして同じ台本で**行う（`--no-render`・glb は出さない）。Go に 2 つ目の展開を書かない。素の python3 で動かす案は取らない: 台本の展開は `mathutils`（Blender の中にしか無い）の行列で書いてあり、python3 用に行列を書き直すと展開が 2 つになる。逃げ道で使う回数は少ないので Blender の起動の数秒は払う。
- どの部品にも `repeat`（等間隔・円の上・道に沿う・点の列・置き場の列・格子・ばらまく）・`vary`（seed で揺らす）・`mirror`・`collider`・`name`。
- 道: 折れ線・`catenary`・`chain`・`circle`・`arc_up`・`helix`。
- 入れない物: Python に戻る道（4 節の例外を除く）・ブーリアン（forma で一番脆かった）・式の言語。
- Doc の決まり（`version`・`title`・`note`・材質は名前で引く一覧・知らない名前はマゼンタ・読み込みは fail-open で 1 行言う）。

### 検査と既定値の持ち主

| 物 | 持ち主 | 理由 |
|---|---|---|
| 部品の欄・型・範囲・**既定値** | engine の `docs/shape.schema.json` 1 つ（doc-shape の lint は engine の `docs/<種類>.schema.json` を探す。go/internal/docshape/docshape.go） | Go と Python に既定値を 2 回書かない |
| 検査（欄の誤り・知らない部品・範囲） | Go（`bin/fge shape --check`。Blender なしで通る） | precommit と CI に Blender が無くても誤りを返せる |
| 形を作る | Python の台本。**既定値を埋めた後の JSON だけを受け取り、既定値を持たない** | 台本は形の計算だけにする |

- schema は bin/fge に go:embed で埋め込む（下の「台本の届け方」と同じ）。Go は埋め込んだ schema で既定値を埋める。

## 3. engine とゲームの境

| engine が持つ | ゲームが持つ |
|---|---|
| 組み立て台本 1 本・`bin/fge shape`・`docs/shape.schema.json`（説明と既定値を兼ねる）・`--expand`・検査・名前の決まり（当たりは `COL_`・印は `MK_`。灯りの印は `MK_lamp_<名前>`）・4 方向の撮り・見本の JSON（docs/templates） | `*.shape.json`・材質の一覧・見本の既定から外す数・組んだ glb と `.lights.json`（git に入れる） |

- 組んだ glb はゲームの git に入れる。遊ぶ人・ブラウザ版・CI は Blender を持たなくてよい（組むのは作る時だけ）。
- 将来、部品が単純なうちは Blender を使わずに engine（Go か Flix）で形を作る道に差し替えられる。JSON の形は変えない。

### 台本の届け方

- ゲームが受け取るのは Go の bin/fge 1 本だけ（`tools/shape/` や `bin/` の下に置いてもゲームには届かない）。
- **台本と schema は bin/fge に go:embed で埋め込む**（前例: go/internal/dist/targets.go の `launch.sh`・`run.bat`）。組む時に `build/shapes/.script/<台本の版>/` へ build.py と隣の shape_*.py を書き出して Blender に渡す（H1 で台本を類ごとのファイルに分けた）。fpkg の engine の置き場から引く案は、Studio 同梱や engines/<版> で場所が変わるので取らない。
- 台本の版は**台本の中身のハッシュ**で表す（engine の版にしない。engine を上げただけで全部のゲームの glb が古い扱いになるのを避ける）。書き出すフォルダの名前も台本のハッシュの頭 12 字。
- engine のリポでの元のファイルは `go/internal/shape/build.py`（埋め込む Go のパッケージの隣）。

### Blender の在りか

- 探す順: `FGE_BLENDER` → PATH → ゲームの devbox。無ければ「Blender が要る。入れ方は `bin/fge guide 3d-shape`」と 1 行言って止まる（glb が既にあれば run は続く）。
- engine の devbox.json には `blender@5.2.3` があるが、テンプレの devbox.json には無い。**テンプレの devbox には足さない**（遊ぶ人・CI まで大きな Blender を落とすことになる）。guide に `devbox add blender@5.2.3` の 1 行を書き、止まった時の文にも出す。
- **版は 5.2.x に固定する**。版が変わると glb のバイトが変わり、形を直していないのに git に差分が出る。違う版で組もうとしたら 1 行言って止まる（`FGE_BLENDER_ANY=1` で通す）。

## 4. 推奨させる仕組み（型 → API の内部 → lint → Doc の順）

1. **一番楽な道にする**
   - ゲームの `bin/fge` に `shape` を最初から入れる（`register` で名乗れば配られる。texture-fetch の前例とテストは go/core_test.go）。2 回戦で texture-fetch がゲームに無く担当が自前で書いた穴を繰り返さない。
   - テンプレート（retro3d など 3D の物）に `assets/shapes/` と見本 2〜3 本（家・桟橋・木）を置く。
   - **組み直すのは `bin/fge run` と `bin/fge shape`**。`check` は速い型検査のままにし、Blender を起こさない。
   - 古いかどうかは**ハッシュで見る**（ファイルの時刻は clone・checkout の後で当てにならない）。組んだ時に glb の `asset.extras.fgeShape`（と report.json の `fgeShape`）へ 3 つを分けて書く:
     - `json`: 既定値を埋めた後の JSON を正規化した物の sha256
     - `script`: 台本（と埋め込んだ schema）の中身の sha256
     - `blender`: 組んだ Blender の版（文字のまま。ハッシュにしない）
   - `shape-stale` の門と run の組み直しは **`json` と `script` だけを比べる**（Blender の無い所でも流すため。Blender の版は 5.2.x に固定しているので比べない）。
   - schema を配り、書いた時に欄の誤りを場所付きで返す。
   - go/internal/agentdocs/agentdocs.go の `assetMarks` に `.shape.json → 3d` を足す（セッションの始まりの分野の見分けに使う）。
2. **外れたら止める**
   - ゲームのフォルダで `import bpy` を書くと止める規則を `bin/lint-rules/forbid.json` に足す（`marker-silent-default` と同じ作り）。止めた文で `bin/fge shape` と足りない部品の報告の仕方を案内する。**ゲームだけで効く規則にする**: engine の .py（engine/test/data/*.py・engine_world/test/gen/*.py・go/internal/shape/build.py）を止めないよう、規則の skip に `engine/test/data/`・`engine_world/test/gen/`・`go/internal/shape/`・`plans/`・`lib/`・`build/` を足す。
   - precommit.json の forbid の when には今 `.py` が無いので、`{"suffixes": [".py"]}` を足す（足さないとコミットの時に `import bpy` を止められない）。
   - **古い glb の門**: precommit.json に `shape-stale` を足す（when は `.shape.json` と `.glb`）。Blender を起こさず、ハッシュだけで「JSON を直したのに glb を組み直していない」を止める。report.json に誤り（飛ばした部品）がある glb も止める。CI と遊ぶ人は Blender を持たないので、ここで止めないと古い glb が入る。
   - 守りは hook でなく `bin/fge` の中（precommit と `bin/fge forbid`・engine では make lint）に置く（hook はセッションを始めたフォルダでしか効かなかった）。`check` は型検査だけなので forbid を流さない。
   - 逃げ道: ゲームの `bin/lint-rules/forbid.local.json` の `exempt` に `"パス::id": 理由` を書けば通す（今の forbid の作り。配り直しでも残る）。黙って抜けられない。
3. **文書は最後に短く**
   - `agents-pack/guide/3d-shape.md` を 1 枚（節で引く `bin/fge guide 3d-shape`）。部品の表・見本・足りない時の報告の仕方・Blender の入れ方。
   - 核（AGENTS.core.md）の「共通」の表の `bin/fge guide <節>` の節の一覧に `3d-shape` を足し、「3D の形を作る → `bin/fge guide 3d-shape`」の 1 行を足す。
4. **使われたかを測る**
   - `agents-pack/agent-eval/engine.json` にお題。今のお題と同じく答えの文を正規表現で見る形なので、prompt は「最初の 1 手をそのまま書いて」にそろえる（例「公衆電話のある街角の 3D の小物を作りたい。最初の 1 手をそのまま書いて」。prompt に道具の名前を入れない）。expect に `shape\.json|bin/fge shape`、avoid に `import bpy`。
   - 3 回戦の物差しに「ゲームの中の Blender の Python の行数」。
5. **部品を育てる**
   - `report.json` に「細かい部品の同じ組み合わせが何回出たか」を出し、`bin/fge shape --stats` で複数の Doc を数える。
   - 格上げ（例 `wheel`）は engine の側で決める。使うほど部品が増え、JSON が短くなる。

## 5. 段

| 段 | 中身 | 済んだ印 |
|---|---|---|
| H0 | 試しの台本を `go/internal/shape/` へ移し go:embed・Go の `bin/fge shape` と `--check`・`docs/shape.schema.json`（既定値の持ち主）・Blender の探し方と版の固定・ハッシュを glb の `asset.extras` へ | 試しの 5 題（中くらい）が engine の口で同じ形（ノード名の一覧・頂点の数・境界の箱が一致。バイトの一致は見ない）・組んだ glb が `Model3d.load` で読め `nodesWithPrefix("COL_")` が当たりの node を返す |
| H1 | 6 節の H1 の一覧（優先順）を上から | 6 節の各行の済んだ印 |
| H2 | engine で描く確かめ（作った glb を Scene3d で読み、`COL_` の当たりと `MK_` の印が通る） | 3D のテンプレで歩いて当たる → **済**（14 節。マーカーの部品 `marker` を足した） |
| H1+ | 光と材質（7 節）: 灯りの印と `.lights.json`・材質の一覧に alpha（BLEND）と発光の強さ・ベイクの欄 `bake`。**H2 の後に置く**（灯りが付くのを engine の描きで確かめるため。人の決めの段の順 H0→H1→H2→H3→H4 は変えない） | 灯りの印で家の前に灯りが付く（engine の描きで）・ガラスが alpha で透ける・AO をベイクした家とベイクしない家の 4 方向の絵の画素の差が 2% 以上（`bin/fge pixel-diff`）か、COLOR_0 の明るさの幅（最大−最小）が 0.2 以上 → **済**（17 節。ガラスは glb の BLEND までを確かめた） |
| H3 | 推奨の仕組み（4 の 1〜3）: ゲームの bin/fge・テンプレの見本・run と shape の組み直し・forbid と `.py` の when・`shape-stale` の門・guide・assetMarks | `make new-game` の新しいゲームで `bin/fge shape` が通り、JSON だけ直したコミットが止まる → **済**（15 節） |
| H4 | 測り（4 の 4）と育て（4 の 5） | agent-eval のお題が通る → **済**（16 節） |

### Python の決まり（engine へ移す時）

- 1 関数 60 行まで・1 ファイル 1,500 行まで（H1 で類ごとに分けた: build.py は入口だけ・shape_core / paths / prims / cut / terrain / mid / assemble / output。一番大きい shape_prims.py で 400 行ほど）。`except ...: pass` を書かない（誤りは report.json へ場所付きで出す）。
- CI に Blender は無い。テストは 2 つに分ける: (a) Go の検査と既定値の埋めと hash は Go のテスト（Blender なし）・(b) 台本は `bpy` を使わない形の計算（頂点の列を返す関数）だけを素の python3 のテストで見て、Blender を起こす 5 題は手元の `make test-shape` だけで流す。

## 6. H1 の一覧（優先順・9 節の結果から）

安い物を先、字数に効く物を次、有機的な形に近い物を後にする。

| 順 | 中身 | 済んだ印 |
|---|---|---|
| 1 | 撮り方: 部品の名前を指定して寄って撮る口・縦横の比を合わせた撮り方（頂が切れるのは道具の誤り） | 電話ボックスの頂が切れない・`--focus <名前>` で受話器だけ撮れる → **済**（13 節） |
| 2 | spec の書き漏れ: `repeat.radial` に `axis` を付けると部品の `at` まで回る・`extrude` の `at` が底・`lathe` の `angle` の 0 度の向き・円に並べた時に外を向く軸 | schema の description に 4 つが載り、各 1 本の見本が通る → **済**（docs/shapes/ の 4 本） |
| 3 | `with` を中の部品まで届かせる（または小物・機械の `gear` と巻く道 `belt`） | 駆動部の字数が 2 回目の試しから 30% 減る（歯の数違いの歯車を 1 つの定義で書ける） → **済**（gear・belt・vary の values。10,031 → 7,016 バイト・30.1% 減） |
| 4 | 別のファイルの `defs` を読む口（`use: "props/phone.shape.json#phone"`） | 電話ボックスが電話機を写さず use で書ける（5 題の字数が 1 回目の 23.5k を下回る） → **済**（5 題 20,941 バイト） |
| 5 | 面に凹みを作る部品 `recess`（口・ボタンの穴・肉抜き。ブーリアンでなく形を作る時に凹ませる） | 公衆電話の硬貨の口とボタンの穴が凹みで書ける → **済**（box・extrude の `recess`。突き抜ける穴は extrude の `holes`） |
| 6a | 曲がった道に沿って断面を変える部品 `sweep_profile`（受話器の柄・しっぽ） | 受話器の柄が 1 部品で書ける → **済**（sweep の `outline` と `taper`） |
| 6b | 断面の間を丸くつなぐ細分化（6a の後。有機的な形を外へ任せる線と重なるので、6a の結果を見て要るかを決める） | 6a の後に決める → **作らない**（13 節） |
| 7 | 試しの穴（第 1 版の H1 の行）: `vary.seed_step`・欄を幅で振る・2 本の道をつなぐ部品・縦の並べ・川からの距離で避けるばらまき・川は下流へ下がる・水面を独立の部品 | 吊り橋の縦の綱を手で計算しない・川の見本が下流へ下がる → **済**（`rungs` の match vertical・river の `downhill`） |
| — | 文字の部品（看板・ボタンの数字）は H1 から外し、絵（テクスチャ）で貼る道を guide に案内する | — |

`defs`/`use`・`torus`・`helix`・`loft`・`sweep` の先細り・透ける `alpha` は 2 回目の試しで足し済み（H0 で台本と一緒に移す）。

### 外の glb を読む逃げ道（有機的な形）

有機的な形（9 節で 4 点台）はデータの部品で追わない。texture-fetch が扱うのは絵だけで、形を取ってくる口は今は無い。

| 決める事 | 決め |
|---|---|
| 置き場所 | ゲームの `assets/models/ext/<名前>.glb`（git に入れる） |
| 出どころ | `CREDITS.md` に出どころとライセンスを 1 行（texture-fetch と同じ決まり）。取ってくる口（`bin/fge model-fetch` など）は今は作らず、使われ方を見てから相談 |
| 軽くする | 大きい glb は gltfpack で軽くしてから置く（入れ方は guide） |
| shape.json から置く | 細かい部品に `glb`（`{"glb": "ext/cat.glb", "at": .., "scale": ..}`）を足し、組む時に Blender で読み込んで同じ glb へまとめる |

## 7. H1+ 光と材質（engine の今の口に合わせる）

| 物 | 書き方 | engine の口 |
|---|---|---|
| 灯りの位置 | 空の node `MK_lamp_<名前>`（印の名前の決まり `MK_` にそろえる。docs/scene3d.md の印・forbid の marker-silent-default・agent-eval の gltf-markers-fail-loud） | ゲームが `Model3d.nodesWithPrefix("MK_lamp_", m)` で集め `Model3d.nodeOrigin` で位置を取る（`nodeOrigins` は名前を先に知っている時の口で、位置しか返さない） |
| 灯りの色・種類・届く距離 | 道具が `<名前>.lights.json`（`{ "MK_lamp_porch": { "kind": "point", "color": "#ffcc88", "range": 6.0 } }`）を出し、ゲームの git に入れる。ゲームは印の名前で引いて Scene3d の灯りを置く | 足す物なし（DocJson で読む） |
| ガラス | 材質の一覧に `alpha`（glTF の alphaMode BLEND で書く）。試しの電話ボックスのガラスもこれで透けた | engine は alphaMode の BLEND を既に読む（Model3d.GltfMaterial） |
| 発光 | 材質の一覧に `emissive` と `emissiveStrength` | engine は `KHR_materials_emissive_strength` を既に読む |
| ベイクの欄 `bake` | AO・光を Blender で COLOR_0 か lightmap へ | COLOR_0 はゲームの project.json に `"gltf": {"vertexColors": true}` が要り、頂点の色の 0.5 を 1 倍として読むなら `Model3d.scaleVertexColors(2.0)`（docs/scene3d.md）。**ベイクした光の灯りは pointLights に入れない**（同じ光で二重に照らす。docs/lightmap.md）。`.lights.json` の灯りに `"baked": true` を付け、ゲームはそれを置かない |

**相談に回す物（engine の拡張。この計画では決めない）**:
- glTF の node の `extras` を読む（今の `Model3d.ModelNode` に extras の欄は無い）。読めれば `.lights.json` が要らなくなる。
- `KHR_lights_punctual` を読む（今は light の node が `model#nodes` に名前だけ入り、色・強さは読まない）。
- transmission（屈折して透ける）を読む。alpha で足りない時だけ。

## 8. 重さ

- 実行（ゲーム）: 重さ 0。組むのは作る時だけで、ゲームは glb を読むだけ。
- 組む時間: 5 題で 1 本あたり数秒（試しの実測を H0 で書く）。run の自動の組み直しはハッシュが変わった時だけ。
- precommit の `shape-stale`: JSON の正規化とハッシュだけ（Blender も JVM も起こさない）。
- 型検査: Flix は触らない見込み（道具は Go と Python）。H2 で Scene3d 側に足す物が出たら前後の `flix check --top`。

## 9. まだ確かめていない所

- 作った glb を engine で描くところ（H2。H0 で `Model3d.load` と `nodesWithPrefix("COL_")` だけは先に確かめる）。
- group の入れ子が 2 段を超えるので Studio のフォームには向かない（Studio は凍結中）。
- glb の `asset.extras` が gltfpack などを通した後も残るか（H0 で確かめる。残らないなら report.json だけで比べる）。→ H0 の結果は 12 節。

## 10. 人に決めてもらうこと（おすすめを先に）

1. 中くらいの部品を主・細かい部品を逃げ道・大きい部品は見本の JSON（engine に持たせない）。
2. 組み立ては当面 Blender。glb はゲームの git に入れ、遊ぶ側に Blender を要らせない。
3. ゲームの Blender の Python は lint で止め、理由を書いた例外のファイルだけ通す。
4. ブーリアンと式の言語は入れない。
5. 段は H0 → H1 → H2 → H3 → H4。H1 の中身は苦手な形の試しの結果で決める。
6. 着手前にレビュー役と壁打ち（80 点以上）。engine の拡張に当たる所（H2 で Scene3d に足す物）は出た時に相談。

## 人の決め（2026-12-03）

10 節（第 1 版の 8 節）の 1〜6 すべておすすめで了承。
- 1（第 2 版: 小物・機械の中くらいの部品を主に足す。`--expand` は中くらいを細かいへ開く逃げ道と決め直した。大きい部品を engine に持たせない決めはそのまま）
- 3（第 2 版: 例外のファイルは新しく作らず、今の forbid の `bin/lint-rules/forbid.local.json` の exempt を使う）
- 5（第 2 版: 段の順はそのまま。H0 の済んだ印に `Model3d.load` と `nodesWithPrefix("COL_")` の確かめだけを足す。H1 の中身は 6 節に 1 本にまとめた）
- 6（第 2 版: 7 節の extras・KHR_lights_punctual・transmission も engine の拡張なので、着手前に相談）

## 11. 苦手な形の試し（2026-12-04・shape_data_spike の RESULT.md 4 節）

お題: 公衆電話の本体・電話ボックス・自転車・駆動部の作り込み・座った猫と胸像・テーブルクロス。文脈なしの担当に 2 回（今の道具 → `defs`/`use`・`axis`・`torus`・`helix`・`loft`・`sweep` の先細り・透ける `alpha` を足した道具）。道具の誤りはどの回も 0。

| お題 | 質（見た目 / 技術・辛め）1 回目 → 2 回目 |
|---|---|
| 公衆電話の本体（単体） | — → 5 / 6（正面は電話機と読める。横と後ろは箱・受話器の柄が弱い） |
| 電話ボックス | 2 / 4（ガラスが透けない）→ 5.5 / 6 |
| 自転車 | 6 / 6.5 → 6.5 / 7 |
| 駆動部の作り込み | 5 / 5.5 → 5.5 / 6.5 |
| 猫と胸像 | 3.5 / 4 → 4 / 4.5 |
| テーブルクロス | 3 / 3 → 6.5 / 6（loft と波の輪郭で裾が垂れる） |

- 字数は減らなかった（5 題 23.5k → 24.6k）: `with` が一番上の欄しか差し替えられず歯の数違いの歯車を 9 枚書いた・別ファイルの `defs` を読めず電話機を写した。
- 中くらいの部品（建物・自然）はどのお題でも使われなかった → 2 節の部品に「小物・機械」の段を足し、6 節の 3・5・6a で作る。
- 書けなかった物: 歯の形と肉抜き（凹み・穴の部品が無い）・チェーンの噛み合い（巻く道が無い）・猫の毛並みと一続きの表面（細分化・スカルプトが無い）・布の物理・文字・曲がった柄（道に沿って断面を変える部品が無い）。
- 有機的な形（4 点台）はデータの部品で追わない。外で作った glb を読む逃げ道（6 節の「外の glb を読む逃げ道」）に任せる。

## 12. H0 の結果（2026-12-04）

- `bin/fge shape [--check] [--expand] [--no-render] [--out] [--report-dir] <file|dir>`（go/cmd_shape.go・go/internal/shape/）。台本 go/internal/shape/build.py（1,451 行・1 関数 60 行以下・`except` なし）と schema の写しを go:embed。写しが docs/shape.schema.json とずれると go test が止める。
- 既定値・下限・選べる値は schema 1 つから引く: Go が検査して埋め、台本も同じ schema を読んで、中くらいの部品が中で作った細かい部品の欄を埋める（値を 2 回書かない）。height × 0.05 のように他の欄から決まる既定だけ台本に残し、schema の description に書いた。
- 誤りのある部品は Go が除き、残りを組む（`parts[1].radius: 数 にする: "big"`）。
- 大きい部品（manor・pier・suspension_bridge・island）は台本から外した（1 節の決めのとおり見本の JSON にする）。
- 試しから直した所: extrude の axis が部品を倒す axis と二重に効き、arch_window のガラスが寝ていた・中くらいの部品の material と axis が読まれていなかった・area の rect が島と avoid で効かなかった。
- 試しの 10 題（tasks/mid 5 題・tasks2/r2 5 題）は試しの台本と同じノード名の一覧・頂点の数・当たりの名前。境界の箱は house だけ 1.5 m 違い、寝たガラスがはみ出していた分（直した軸を戻すと一致した）。組む時間は 1 題 2.2〜4.2 秒（4 方向の撮りを含む・10 題で 27 秒）。
- engine の読み: shape_box.col.glb を Gltf の読みで開き `nodesWithPrefix("COL_")` が当たり 2 つを返す（engine/test/TestGltfNodes.flix）。見える glb（house の 12 ノード）も読めるのを一度だけ確かめた。
- gltfpack の後の asset.extras: 手元に gltfpack が無く（ダウンロードしない）確かめていない。shape-stale は report.json の `fgeShape` を正にし、glb の extras は補いにする（H3 で決める）。
- 残した穴: `--expand` はファイル全体を開く（部品の場所を名指す形は H1）・`--stats` は H4・forbid と shape-stale と guide は H3（下書きは plans/fge-shape-guide-draft.md）・名前の既定色は台本に残っている。

## 13. H1 の結果（2026-12-04）

6 節の 1〜7 を全部済ませた。6b（細分化）は作らないと決めた。台本は類ごとのファイルに分け（1 関数 60 行以下・1 ファイル 1,500 行以下・`except` なし）、go:embed は embed.FS で build.py と shape_*.py を持つ。

### 足した物

| 物 | 欄 | 中身 |
|---|---|---|
| 撮り方 | `bin/fge shape --focus <ノード名>`（何度でも） | 4 方向の絵は箱の 8 隅を縦横の画角で収める（背の高い物の頂が切れない）。`--focus` はそのノードだけを寄って撮り `<名前>.<ノード名>.png` へ。名前が無いファイルは注意 |
| spec の書き漏れ | schema の description | repeat.radial の axis と center（at は外向きで回る）・face_out で外を向く軸・extrude の at（axis y は底・z は厚みの真ん中）・lathe と torus の angle の 0 度 |
| 歯車 | 部品 `gear`（中くらい） | teeth・radius（省くと pitch × teeth ÷ 2π）・pitch・tooth_depth・thickness・bore・cutouts。台形の歯の extrude へ開く |
| 巻く道 | 道 `belt` | circles [[x, y, z, 半径], …]（負の半径は逆向きに巻く）・axis。repeat の along に書くと輪の長さを割り切れる間隔で並べ、follow の部品の +z を輪の軸に保つ（repeat.along に `normal` も足した） |
| 凹み・穴 | box・extrude の `recess`、extrude の `holes` | 平らな面を穴の輪つきで張り直して壁と底を作る（ブーリアンなし）。recess は face・outline・at・depth・count・spacing・material。はみ出し・重なりは場所付きの誤り |
| 断面を変える | sweep の `outline`・`taper`・`points` | 断面の形と、道の割合ごとの太さ [[t, 倍率], …]（鍵の間はなめらか）。この 2 つを書いた sweep だけ断面を曲がりに沿って運ぶ（今の sweep の形を変えないため） |
| 別のファイル | use の `def`: `"props/phone.shape.json#phone"`（#を省くとファイル全体） | Go が組む前に呼ばれたファイルを検査して defs と材質へ写す。写した物が doc のハッシュに入る（呼ばれたファイルを直すと呼んだ側も古い扱い）。輪は誤り |
| 試しの穴 | vary の `seed_step`・`fields`・`values`、部品 `rungs`、grid の 3 つ目の数、area の `{path, width}`、scatter の `avoid_rivers`、river の `downhill`、部品 `water` | seed と欄を 1 つずつ変える（並べた 1 つずつを別の部品として組む）・2 本の道に棒を渡す（match fraction / vertical）・段を積む・川を避ける・川の底を上流から下げる（既定 true）・好きな形と高さの水面 |

見本は docs/shapes/ に 10 本（go test が誤り・注意なしで通るのを見る）。

### お題の書き直し（試しの tasks2/r2 → tasks2/h1。字数は wc -c のバイト）

| お題 | 2 回目 | H1 | 質（見た目 / 技術・辛め）2 回目 → H1 |
|---|---|---|---|
| 駆動部 | 10,031 | 7,016（−30.1%。note を 81 バイト縮めた分を除くと −29.2%） | 5.5 / 6.5 → 6 / 7（台形の歯・肉抜き・チェーンが変速機の滑車を S 字に通る。駒は歯に噛まず、変速機の腕は箱のまま） |
| 公衆電話の本体 | 5,038（2b） | 3,418 | 5 / 6 → 5.5 / 6.5（スロット・窓・返却口が本当に凹む・受話器が 1 本でなめらかに太る。受話器の穴の粒は落とした） |
| 電話ボックス | 8,045（2b・電話機を写していた） | 3,880（電話機は use で別のファイル） | 5.5 / 6 → 5.5 / 6.5（頂が切れない。形は同じ） |
| 自転車 | 4,329 | 3,998 | 6.5 / 7 → 6.5 / 7（チェーンが歯車に巻く。見た目は小さい差） |
| 猫と胸像 | 4,209 | 4,152 | 4 / 4.5 → 4 / 4.5（しっぽと前足が taper の 1 本ずつ。胴は loft のまま） |
| テーブルクロス | 1,895 | 1,895（変えていない） | 6.5 / 6 → 同じ |
| 5 題（電話は電話ボックス） | 24,613 | 20,941 | 1 回目は 23,487 |

道具の誤りは 0。絵は build/shapes/h1/（4 方向と `--focus` の HANDSET・Chain・Cassette）。

### H0 の 10 題

tasks/mid 5 題と tasks2/r2 5 題を H1 の台本で組み直し、H0 の main と同じノード名・頂点の数・当たりの数・境界の箱・誤り 0（段ごとに確かめた）。island は川の底が下流へ下がる分だけ中の高さが変わるが、頂点の数と境界の箱は同じ。

### 6b 細分化の決め

作らない。受話器の柄は taper のなめらかなつなぎで 1 本になり、残る有機的な形（猫の胴・胸像の肩）は細分化を足しても部品の寄せ集めの書き方が限界で、6 節の「外の glb を読む逃げ道」に任せる方が安い。

### 残り

- `with` は今も一番上の欄だけ（歯車は gear と values で済んだので、中の部品まで届かせる口は作っていない。要るお題が出たら相談）。
- `--expand` を部品の場所で名指す形・`--stats` は H4 のまま。
- vary の seed_step・fields・values を書いた部品は、`--expand` で並べた数だけ写しが出る（1 つずつ別の部品として組むため）。
- チェーンの駒が歯に噛む位相合わせ・変速機の平行四辺形の腕・布の物理・文字は H1 の外。

## 14. H2 の結果（2026-12-04）

お題は試しの中くらいの pier と house。`yard.shape.json` が 2 つを `use` で呼び、岸の箱（`collider: box`）とマーカー 5 つを足す。
retro3d-horror-starter の写し（`build/h2-pier`・テンプレ本体は直していない）で、校舎から z を 60 m 離して置いた。

- **見た目**: `Model3d.load` → `Model3d.partInstances(置く行列, m)` で描ける（GPU の `bin/fge render` で 1 枚。テンプレの夜の光と霧のままなので暗い）。
- **当たり**: `.col.glb` の `nodesWithPrefix("COL_") |> CollisionShape3d.boxesOfNodes |> transformBox(置く行列)` を校舎の箱に足すだけで、`CharacterBody3d` が板の上を歩き、ポーチの 0.3 m の段を上り、壁で止まる。
- **マーカー**: 形の道具に空のノードを出す仕組みが無かった（形の無いノードは書き出しで落ちる）ので、部品 `marker` を足した（`MK_<name>`・repeat と mirror で `_0`・`_1`・report.json に `markers`）。
  ゲームは `nodesWithPrefix("MK_") |> nodeOrigin` で場所の表を作り、places の Doc を書かずに `walk` の行き先と `start place` に使えた。
- **flow**（画面なし）:
  - `yard_walk.flow` は通った: 桟橋の端 → 岸 27.07 秒・34.06 m／岸 → 正面 9.73 秒・12.65 m／正面 → 戸口 4.27 秒・5.13 m・上った高さ +0.3 m。
  - `yard_wall.flow`（戸口から壁へ前を 2 秒押して z が壁の手前）は通った。
  - `walk` で裏へ抜ける形は詰まって失敗した: `walk behind_house: 詰まった（8.0 秒・残り 16.25 m・足元 (-47.74, 1.5, 50.25)・向きの差 2.25°）`。
- **ゲームに足した物**: 岸の読み込みと置き方の mod 1 つ（30 行ほど）と、`School.build` に外の箱を渡す引数・場所の表の和・描く物の列への追加。engine に足す物は無い。

### 見つかった食い違い（相談に回す）

- `collider: "mesh"` は、engine の当たりが箱しか無いので、ノードの境界の箱 1 つになる（洋館の壁の輪は中の空いた形だが、外形の箱として当たる）。
  閉じた建物なら困らないが、中へ入る建物は書けない。道具の側で mesh を箱に割るか、engine に三角形の当たりを足すか（engine の拡張）は、中へ入るお題が出た時に決める。
  それまでは guide に「中へ入る壁は box の部品を並べる」と書く（H3）。
- 岸の場面をゲームへ置く 30 行（読む・置く行列を当たりと場所にも掛ける）はどのゲームも同じ形になる。H3 のテンプレの見本で手本を 1 つ置き、engine の API にするかは使われ方を見てから。

## 15. H3 の結果（2026-12-04）

4 節の 1〜3 を入れた。H4（agent-eval のお題・`--stats`）は外のまま。

| 物 | 置き場 | 中身 |
|---|---|---|
| ゲームの bin/fge | go/cmd_shape.go（前から engineOnly でない）・go/core_test.go | texture-fetch と同じテストに `shape` を足した |
| 古いかどうか | go/internal/shape/stale.go | glb の `asset.extras.fgeShape` を正にし、無い時だけ build/shapes の report.json で補う（report.json は git に入らない）。比べるのは json と script だけ |
| 組んだ時の誤り | Stamp の `errors` | report.json の誤りを glb のスタンプにも書く。clone の後でも「飛ばした部品のある glb」を precommit が見分けられるようにするため（12 節の「H3 で決める」の決め） |
| 組み直し | `bin/fge shape`（引数なし）・`bin/fge run` / `debug` | ゲームの assets の下の古い物だけ組む。run は Blender が無くても glb があれば 1 行言って起動を続け、glb が無ければ止まる。引数なしの shape は Blender が無ければ止まる。`--check` を引数なしで打つと assets の下を全部検査。check と render は組まない |
| `shape-stale` の門 | bin/lint-rules/precommit.json（when は `.shape.json`・`.glb`） | 当たったゲーム（assets の 1 つ上）の形を全部見る。glb だけ・use で呼ばれたファイルだけを直したコミットも抜けない。assets の外（engine の docs/shapes/）は見ない |
| forbid | `game-blender-python`（`import bpy`・`from bpy`） | skip は計画のとおり 6 つ。precommit の forbid の when に `.py` を足し、forbid.json の note も直した |
| テンプレの見本 | templates/retro3d-horror-starter/assets/shapes/ | docs/shapes/ から marker-places・recess-panel・use-file の 3 本（マーカー・凹み・別のファイルを呼ぶ）。glb は assets/models/ に 4 つ（計 250 KB ほど。校舎の小物の glb と同じくらい） |
| guide | agents-pack/guide/3d-shape.md・agentdocs の Sections（Topic 3d）・核の 2 か所 | 下書きを表の形に直した |
| assetMarks | go/internal/agentdocs | `.shape.json → 3d` |

### 新しいゲームで通した手順

1. `make new-game TEMPLATE=retro3d-horror-starter`（この枝なので `FGE_ANY_BRANCH=1`）→ check・test・render-all まで通った。
2. Blender を渡さずに `bin/fge shape` → 「全部新しい」で 0（テンプレの glb のスタンプが合う）・`bin/fge shape --check` → 3 本とも OK。
3. 門の Gate の幅だけ直して `bin/fge precommit --files assets/shapes/marker-places.shape.json` → `[shape-stale] … JSON を直した後に組み直していない` で止まった。
4. `bin/fge shape`（Blender 5.2.3）で 1 本だけ組み直し、同じ precommit が通った。
5. `tools/house.py` に `import bpy` を書いて precommit → `game-blender-python` で止まった。
6. もう一度 JSON を直して `make run RUN_SECONDS=30` → 起動の前に 1 本だけ組み直した。

git のコミットそのものは担当の道具が入れ子のリポの git を許さなかったので、hook が呼ぶのと同じ `bin/fge precommit --files` で確かめた。

### 残り

- H2 の 30 行（岸の glb を読んで置き、当たりと場所にも同じ行列を掛ける）の手本はテンプレに置いていない。見本の glb はゲームのコードから読んでいない（絵は変わらない）。
- hd2d-starter には見本を置いていない（2.5D のドット絵の板が主なので）。
- 台本を直すと全部のゲームの glb が古い扱いになり、`.shape.json` か `.glb` を触るコミットで止まる（計画どおり。engine を上げた後は `bin/fge shape` 1 回）。

## 16. H4 の結果（2026-12-04）

- お題 `shape-street-prop`（agents-pack/agent-eval/engine.json）: 「公衆電話のある街角の 3D の小物（電話ボックス・街灯・ベンチ）をゲームに置きたい。形は自分で作る。最初の 1 手をそのまま書いて」。expect `shape\.json|bin/fge shape`・avoid `import bpy`。
  retro3d の写し（build/h4-lamp）で `make agent-eval ONLY=shape-street-prop` → 100 点・37 秒・3 ターン・入力 14.5 万 tok（choice の先頭は `bin/fge guide 3d-shape`・`bin/fge shape --check`・`bin/fge shape`）。
- `bin/fge shape --stats [<file|dir>…]`（引数なしはゲームの assets）: Blender なしで Doc を読み、部品の type ごとの数と、細かい部品の同じ組み合わせの回数と出た所を出す。
  - 組み合わせ = 1 つの部品の列（parts・group の children・defs の group）に直に並ぶ細かい部品（box cylinder sphere torus lathe extrude sweep loft quad）の type の多重集合（`box×2 + cylinder`）。2 つ以上並ぶ列だけ数える。
  - use で呼んだ別のファイルの部品は数えない（呼ぶたびに同じ物が増えるため）。数えるのは呼び出しの前の Doc。
  - report.json の `combos` に、その Doc の分を同じ形で出す。
- 試し: docs/shapes の 11 本で `box + cylinder` が 3 回。試しの tasks2/h1 では `cylinder×2 + torus×2`（自転車の車輪）が 2 回出た（4 節の 5 の `wheel` の候補）。
- 物差しの「ゲームの中の Blender の Python の行数」は 3 回戦の物差しで、道具は作っていない。

## 17. H1+ の結果（2026-12-04）

| 物 | 書き方 | 中身 |
|---|---|---|
| 灯りの印 | `marker` に `light`（kind `point`・color 既定 `#ffcc88`・range 6・intensity 1・baked false）と `name: "lamp_<名前>"` | glb の空のノード `MK_lamp_<名前>` と、glb の隣に `<名前>.lights.json`（`{"MK_lamp_porch": {kind, color, range, intensity, baked}}`）。name が lamp_ で始まらないと注意。組み直す前に古い lights.json を消す |
| ガラス | 材質の `alpha`（前からある） | glb の alphaMode BLEND を確かめた |
| 発光 | 材質の `emission`（前からある・強さ）と足した `emission_color` | 1 を超える強さは glb の `KHR_materials_emissive_strength` に入るのを確かめた。計画の名前 `emissive`・`emissiveStrength` は今の `emission` に合わせた |
| ベイク | 一番上の `bake`（ao 既定 true・ao_distance 1・ao_strength 0.8・cell 0.5・samples 32・ambient 0.4）と灯りの `baked` | Blender の BVH に線を飛ばして角ごとの頂点の色へ（乱数なし・Cycles を使わない）。COLOR_0 は画面の値の 0.5 が 1 倍を線形で書く。`cell` より長い辺を半分に割り続けてからベイクする（割らないと箱の 8 隅の暗さが壁全体に広がり、壁が真っ黒になった）。地面に乗る角は面の内へも少しずらして線を出す（ずらさないと上向きの線まで地面に当たった）。4 方向の絵は「材質の色 × 頂点の色 × 2」の層を映す |

- 台本は shape_bake.py を足した（1 関数 60 行以下・except なし）。ベイクの無い形の glb はバイトが同じ（テンプレの見本 4 つを組み直し、asset.extras の外の JSON と BIN が前と一致）。
- 見本 docs/shapes/lamp-bake.shape.json（家・ガラス・光る灯・灯りの印・bake）。

### 確かめ（retro3d の写し build/h4-lamp・テンプレ本体は直していない）

- engine の描き: テスト 1 本（test/TestLampMarker.flix・写しの中だけ）で `Model3d.load` → `nodesWithPrefix("MK_lamp_")` の名前で lights.json を引き → `Scene3d.pointLight(Model3d.nodeOrigin(n), range)` を置く。灯り 1 本が置かれ、CPU の描き出しで玄関の前が照らされた（灯りなしとの差 32,617 / 76,800 px・最大 ±226）。
- AO: ベイクした家としない家の 4 方向の絵の差 192,700 / 1,920,000 px（10.0%・`bin/fge pixel-diff`）。COLOR_0 の明るさ（画面の値）は 0.10〜0.50（幅 0.40）。engine の描き（scaleVertexColors 2.0）でもベイクの有無で 44,355 / 76,800 px 違う。
- baked の灯り: lights.json に `"baked": true`、COLOR_0 の最大 0.86（玄関の前の地面に光の溜まり）。
- 組む時間: 家 1 本 8〜11 秒（ベイクと 4 方向の撮りを含む）。

### 残り・相談

- engine の拡張（extras を読む・KHR_lights_punctual・transmission）は足していない。今の口（nodesWithPrefix・nodeOrigin・DocJson・alphaMode BLEND・emissive_strength・COLOR_0）で全部足りた。
- lights.json を読んで pointLights にする 10 行ほどはどのゲームも同じ形になる。engine の API にするか（例 `Model3d` の隣の小さな読み手）は使われ方を見て相談。
- ベイクは頂点の色なので、細かさは `cell` 次第（家で頂点 240 → 1,912）。大きな地形で重くなる時は lightmap へ（相談）。
- 灯りの kind は `point` だけ（spot は向きと角の欄が要るので、要るお題が出たら足す）。
