# 生成の仕組みを FlixGE へ移す計画

2026-12-26（3 版。レビューは 1 版 70 点、2 版 81 点。2 版の指摘を反映した後の採点はしていない）。
見本（素の JavaScript の頁。手元だけに置き、このリポジトリには入れていない）で確かめた作り方を、FlixGE で使える形にする計画。
段階 0 の測定と、`scatter` の実装まで終わった（2026-12-26）。`shape-grammar` と `grid-level` の型は案で、コンパイルしていない。
下調べは [procgen-migration.notes.md](procgen-migration.notes.md)。

## 1. 結論

- **エンジン本体は変えずに始める。** 移すのはプラグイン 3 個と、それを使うゲームの見本。
- **移すのは計算だけ。** 間取りを作る、部品を組み立てる、ばらけさせて置く、の 3 つ。色・質感・仕上げはゲームごとに決めるので、画風 16 種は移さない。
- **最初に測る。** 1 場面だけを Flix で組み、作る時間と描く時間をデスクトップとブラウザで測ってから、プラグインの形を決める。
- エンジンの拡張は、測って足りないと分かった物だけを、その時に相談する（5 節）。

## 2. 見本から分かったこと

| 分かったこと | 計画への反映 |
|---|---|
| 1 つの間取りから複数の画風を描き分けられた | 間取りの計算に、色や質感を持たせない |
| 採点は 7 回目から 15 回目まで平均 76.9〜78.3 で横ばい。残る差で一番大きいのは人物と敵の作り込み | 人物はこの仕組みの範囲に入れない。Blender などで作る |
| 整った四角の並びは不自然に見える。大小を混ぜた石積みと、同じ物を隣に置かない割り当てが効いた | ばらけさせる計算を独立したプラグインにする |
| 立ち位置と、その手前を空ける条件で、見え方が大きく変わった | 見通しの良い立ち位置を選ぶ計算を入れる |
| 直しの多くは、穴・浮き・めり込み・隠れだった | 作った直後に問題の一覧を返す。黙って直さない |

## 3. 置き場所の分け方

| 置き場所 | 入れる物 |
|---|---|
| プラグイン（`plugins/`、`code: copy`） | 同じ seed から同じ結果が出る純粋な計算。画風もジャンルも知らない |
| ゲーム | 部品のメッシュ、質感、色、光、仕上げ、カメラ、升や部品の意味 |
| エンジン | 今は何も足さない |

見本の 4 つの表は、FlixGE では次に当たる。

| 見本の表 | FlixGE での形 |
|---|---|
| 部品 KITS | ゲームの関数「部品の種類と大きさ → メッシュと材質」 |
| 質感 SKINS | `App.withGeneratedTextures` に渡す絵、または `project.json` の絵 |
| 仕上げ FIN | `PostStack`・`Scene3d.PsxLook`・`Scene3d.Resolution.Design`・`Environment3d` の `toonSteps`。色数の丸めなど足りない物は `PostStack.withCustom` |
| カメラ CAMS | ゲームのカメラ。三人称は既存の `third-person` プラグイン |

## 4. プラグイン

3 個とも Core で、互いに頼らない。共通の決まり:

- 公開する関数は 1 個につき 6 つ以下。
- 乱数は引数の seed と `Noise.hash2Unit` だけから作る（デスクトップとブラウザで同じ値になる）。三角関数は `PortableMath` を使う。
- 読み込みで 1 回だけ呼ぶ。毎コマ呼ばない。
- 単位は m。以下の型は案で、段階 0 の結果を見て直す。`Vec2`・`Vec3`・`Rect2` は `use fge::{...}` で入れる。

### 4.1 `shape-grammar` — 箱を分けて部品を並べる

建物、門、棚、武器、敵の装備のように、大きな形を分けて部品で埋める物に使う。

```flix
pub mod Plugin.ShapeGrammar {
    pub enum Axis with Eq { case X case Y case Z }
    pub enum Size { case Meters(Float64) case Relative(Float64) }
    pub type alias Sides = { thickness = Float64, front = String, back = String, side = String, top = String }
    pub enum Rule[k] {
        case Part(k)                                // 部品を 1 個置く
        case Empty
        case Split(Axis, List[(Size, String)])      // 軸に沿って分ける
        case Repeat(Axis, Float64, String)          // 約 n m ごとに繰り返す。余りは均等に配る
        case Faces(Sides)                           // 箱の外側を、厚みのある面に分ける
        case Choose(List[(Float64, String)])        // 重みで 1 つ選ぶ
        case Overlay(List[String])                  // 同じ箱に重ねる
        case FirstFit(List[(Vec3.Vec3, String)])    // 入る大きさの物を上から選ぶ
    }
    pub enum Problem with Eq, ToString {
        case UnknownRule(String)                    // 指した名前の規則が無い
        case TooDeep(String)                        // 規則が終わらない
        case DoesNotFit(String)                     // 分ける長さの合計が箱を超えた。FirstFit でどれも入らない
        case InvalidRule(String)                    // 繰り返す長さが 0 以下、重みの合計が 0 など
    }
    pub type alias Placed[k] = { kind = k, center = Vec3.Vec3, half = Vec3.Vec3, yaw = Float64, seed = Int32 }
    pub type alias Built[k] = { placed = List[Placed[k]], problems = List[Problem] }
    pub def build(rules: Map[String, Rule[k]], start: String, seed: Int32, size: Vec3.Vec3): Built[k]
}
```

- **座標**: 渡した箱の真ん中が原点。`center` は部品の真ん中。
- **向き**: `Faces` の中では、どの面でも X が横幅、Y が高さ、+Z が外側になる。正面・裏・左右・上に別の規則を書けるので、扉は正面だけに付けられる。同じでよい面には同じ名前を書く。
  角は正面と裏が受け持ち、左右の面は厚みの分だけ短くして重ねない。上の面は横の面の上端に載せ、横の面はその厚みの分だけ低くする。
- **`yaw` と `half`**: `yaw` はラジアンで、0 の時に +Z を向く。`half` は `yaw` を掛ける前の値。当たり判定は `CollisionShape3d.box3d` を `transformBox` で回して作る。
- **長さ**: `Relative` は、`Meters` を引いた残りを分ける比。
- **規則は名前で指す**: 入れ子にしないので、1 行ずつ足せる。JSON の Doc にも出せる。
- **`Placed#seed`**: 親の seed、規則の名前、同じ親の中でその名前が何番目か、の 3 つから作る。ある枝の中を変えても、ほかの枝の部品は変わらない。例: 1 階の窓を増やしても、2 階の窓は変わらない。
- 当たり判定は、ゲームが `placed` から選んで箱にする。
- 専用の言語とノードエディタは作らない。

### 4.2 `scatter` — ばらけた配置と、不揃いな輪郭（2026-12-26 に作った）

草、木、小物、敵、アイテム、石畳、石積みに使う。2D でも使える。口と使い方は `plugins/scatter/README.md`。

- `place(density, area)`・`spotsOf`・`near`・`outlineOf`・`assignKinds` の 5 つ。
- 最初の案の `buildRows`（段で割る石積み）はやめた。段で割ると、整列した四角に戻る。遺跡では「大きい順に置いて、重み付きの境目で切る」計算 1 つで、壁・床・壁の上・奥の岩が全部できた。
- 点に大きさを持たせた。大小を混ぜると、小さい物が大きい物のすき間に入る。

### 4.3 `grid-level` — 升目の間取りを作って調べる

迷宮、洞窟、村、ローグライク、タワーディフェンスの地形に使う。返すのは升の集合だけで、升が床か水か草かはゲームが決める。

```flix
pub mod Plugin.GridLevel {
    pub type alias Cell = (Int32, Int32)
    pub type alias RoomArea = { center = Cell, radius = Cell }
    pub type alias RoomSettings = { columns = Int32, rows = Int32, count = Int32, minRadius = Int32, maxRadius = Int32, gap = Int32 }
    pub type alias CaveSettings = { columns = Int32, rows = Int32, openRatio = Float64, smoothing = Int32 }
    pub type alias Steps = { columns = Int32, rows = Int32, canStep = (Cell, Cell) -> Bool }
    pub enum Problem with Eq, ToString {
        case Unreachable(Cell)                      // start から行けない
        case NoWayBack(Cell)                        // 行けるが start へ戻れない
    }
    pub def placeRooms(s: RoomSettings, seed: Int32): List[RoomArea]
    pub def buildCave(s: CaveSettings, seed: Int32): Set[Cell]
    pub def distancesFrom(steps: Steps, start: Cell): Map[Cell, Int32]
    pub def pathTo(steps: Steps, start: Cell, goal: Cell): Option[List[Cell]]
    pub def findViewpoints(blocksView: Cell -> Bool, count: Int32, path: List[Cell]): List[{ cell = Cell, yaw = Float64 }]
    pub def check(steps: Steps, start: Cell, required: List[{ cell = Cell, needsReturn = Bool }]): List[Problem]
}
```

- `placeRooms` は重ならない部屋を置く。部屋は中心の升と半径で表すので、幅は 2 × 半径 + 1 の奇数になる。
  `Plugin.RoguelikeKit.Room` と同じ表し方で、形の番号と反転を足せば `contains` に渡せる。通路は中心の一覧を `Plugin.Corridor.connect` に渡して作る。
- `buildCave` は、つながった 1 つの洞窟だけを返す。離れた小さな穴は捨てる。
- **小さすぎる結果**: 盤が狭いと、`placeRooms` は `count` より少なく、`buildCave` は少ない升を返す。返した数を見て、足りなければ seed を 1 足して作り直す。回数の上限も持つ。この例を README と `example.flix` に入れる。
- `Steps` の `canStep` が受けるのは「どこから、どこへ」。段差、階段、一方通行を扱える。隣は上下左右の 4 つ。盤の外は関数の側で断るので、探索は必ず終わる。
- `findViewpoints` は、道の上で奥まで見通せて、目の前が壁でない向きを選ぶ。見る距離は 64 升までで止める。
- `check` の `needsReturn` が偽の升は、戻れなくても問題に数えない。飛び降りた先が出口の間取りに使う。

経路を引く口の使い分け:

| 場面 | 使う物 |
|---|---|
| 入れる升かどうかだけで決まる | コアの `GridSearch`、`grid-pick` の `pathTo` |
| 段差や一方通行がある | `grid-level` |

### 4.4 まだ作らない物

| 物 | 作る条件 |
|---|---|
| 間取りから崖・土手・岩のメッシュを作る部品 | 2 本目のゲームでも同じ形で要った時 |
| 石・板・漆喰の模様を計算で塗る部品 | 同上。先にゲームの中で書く |
| 骨組みからドット絵を作る部品 | `rig2d` と役割が重ならないか確かめてから |
| 川や侵食でできた地形 | 必要なゲームが出た時。元の論文の式を確かめてから始める |
| HUD | この計画の外。UI の土台の仕事で扱う |

## 5. エンジンへの相談が要るかもしれない物

どれも今は足さない。右の結果が出た時だけ、案と数字を持って相談する。

| 候補 | 今の口でできること | 相談する条件 |
|---|---|---|
| なめらかな丘の当たり判定 | `CharacterBody3d` は傾けた箱を坂として歩ける（既定 45° まで）。段差も上れる | 升ごとに傾けた箱を並べて歩き、継ぎ目で止まる・浮くのが直せない時 |
| 遊んでいる途中に次の階を作る口 | 起動時は `LoadProgress.parMapWithProgress` が部品ごとに並列で作り、ウィンドウも応答する。遊んでいる途中の `App.withBackgroundLoad` は素材を読むための物で、生成に使えるかは未確認 | ゲーム側で数コマに分けても、コマ落ちが残る時 |
| 1 つの材質で多くの絵を使うテクスチャ配列 | 1 枚の絵に並べ、`withMaxMipLevels` でにじみを抑える | 1 枚にまとめても draw call が足かせになる時 |

## 6. 段階

各段階の終わりで止め、結果を見せてから次へ進む。段階 1 以降は、実装の前に型の案をレビューに出す。

| 段階 | 作る物 |
|---|---|
| 0 | ゲーム 1 本、測定の表 1 枚 |
| 1 | プラグイン 2 個、AI での小さい試し 1 回 |
| 2 | プラグイン 1 個、AI での小さい試し 1 回 |
| 3 | 画風とジャンルの違うゲーム 1 本 |
| 4 | AI が作るゲーム 2 本以上 |

### 段階 0　1 場面で測る

- Workspace に新しいゲームを 1 本作り、「斜め見下ろしの地下遺跡」を Flix で組む。壁・床・岩・小物・当たり判定まで。
- この場面を選ぶ理由: 石積み、小物、当たり判定、暗い光が全部入る。カメラが遠いので、人物の出来に左右されにくい。
- 計算はゲームの中に書く。プラグインはまだ作らない。
- 坂を 1 本と丘を 1 つ足し、傾けた箱の継ぎ目を `CharacterBody3d.simulate` で歩かせる。
- ブラウザ版は、材質の組み合わせを `web/shader-variants.json` に載せてから書き出す。

| 測る物 | デスクトップの条件 | ブラウザの条件（PC の Chrome） |
|---|---|---|
| 間取りと部品の配置を作る時間（起動して 1 回目） | 0.3 秒以下 | 1 秒以下 |
| メッシュと絵まで作る時間（起動して 1 回目） | 2 秒以下 | 5 秒以下 |
| 上を `parMapWithProgress` で作った時間 | 記録だけ | 記録だけ。並列になるかも見る |
| 1 コマ | p99 が 12 ms 以下。`FLIX_GE_FRAME_STATS=1` と `FLIX_GE_NO_VSYNC=1` で測る | `bin/fge web-perf` の `cpuMedian` が 8 ms 以下。`over16ms` も記録 |
| 配置の hash（`StateHash`） | 2 回とも一致 | デスクトップと一致 |

**測った結果（2026-12-26・`~/flix-games/ruins-bench`・seed 7・三角形 約 137 万・M5 Pro）**

| 測る物 | デスクトップ | ブラウザ（ヘッドレスの Chrome・1440x900） |
|---|---|---|
| 間取りと配置 | 0.20〜0.24 秒（合格） | 0.36 秒（合格） |
| メッシュと絵まで（合計） | 並列 0.9〜1.1 秒・直列 1.3〜1.4 秒（合格） | 3.5 秒（合格・5 回とも同じ） |
| 並列の効き目 | 合計で 2〜3 割短い | 無い（直列と同じ） |
| 1 コマ | **未測定**（見えるウィンドウの許可待ち） | `cpuMedian` 3.7 ms・p99 4.9 ms・`over16ms` 0（合格） |
| 配置の hash | 毎回一致 | デスクトップと一致 |

- CPU を 4 倍遅くした Chrome では、作り終えるまで 14.5 秒・1 コマ 14.2 ms。スマホ向けには、部品を減らすか、作る量を分ける必要がある。
- 隠れたブラウザのタブでは、作り終えるまで 15.5 秒かかった（1 回だけ）。原因は未確認。
- 丘は一辺 1 m の傾けた箱だと 1 コマで最大 76 mm 跳ねた。0.5 m で 28 mm、0.25 m で 20 mm。0.5 m を採用。止まる・浮くは無く、エンジンへの相談は要らない。
- デスクトップの 1 コマは `FLIX_GE_NO_VSYNC=1` を使わず、`FLIX_GE_FRAME_STATS=1` の間隔から「画面待ち」を引いて測る（ウィンドウまわりの停止を避けるため）。

**ブラウザを軽くした結果（同じ日・絵は 4 場面とも画素の差 0・テスト 42 件合格）**

| 測る物 | 直す前 | 直した後 |
|---|---|---|
| 作る時間の合計 | 3.5 秒 | 1.4 秒（WebGPU・WebGL2 とも） |
| 頁を開いてから最初のコマまで | 測っていない | 2.8〜3.1 秒 |
| CPU 4 倍遅い: 作る時間 / 最初のコマまで | 14.5 秒 / 測っていない | 5.9 秒 / 11.0 秒 |
| 1 コマの CPU（中央値） | 3.7 ms | 3.7 ms（WebGL2 は 4.1 ms・CPU 4 倍遅いと 15.8 ms） |

- 重かった原因は 2 つ。絵の画素ごとに noise の格子を引き直していた（1.47 秒 → 0.11 秒）。奥の岩の高さを頂点ごとに計算し直していた（0.79 秒 → 0.07 秒）。どちらも先に表を作って引く。
- `Float64.tryToInt32` は Option を作るので、画素や頂点ごとには使わない（`RuinLayout.floorInt`）。
- エンジンの `Mesh3d.computeTangents`（法線マップ用の接線）を、結果を変えずに書き直した（承認済み・未リリース）。0.151.0 のこの関数だけを替えて比べると、生成の後の準備が 1.0 秒 → 0.45 秒、最初のコマまでが 2.9 秒 → 2.3 秒。CPU 4 倍遅い時は 11.4 秒 → 8.9 秒。遺跡の全メッシュの指紋は一致し、4 場面の画素の差は 0。
- 1 コマの中身は細かく分かれ、突出した所は無い。ゲーム側の計算は約 0.2 ms。

- 条件の数字は案。1 回目の測定で見直す。測り方は `docs/web-export.md`「ブラウザで重さを測る」と `docs/performance.md` に従う。
- 見えるウィンドウで測る必要がある時は、開く前に許可を取る。
- 条件を超えた時は、升と部品の数を減らし、`staticGroup` と `MultiMesh3d` のまとめ方を見直す。それでも超えたら止めて報告する。

### 段階 1　`scatter` と `shape-grammar`

- 段階 0 の計算から取り出し、ゲームの方をプラグインに置き換える。
  名前の付け方で seed が変わるので、置き換えの前後で比べるのは画素でなく、穴・重なり・はみ出しの検査の結果。
  見た目が悪くなっていないかは、同じ立ち位置の前後の絵を 2〜3 枚並べて見る。
- 地形以外の例を 1 つずつ作る。`shape-grammar` は棚か武器、`scatter` は 2D の敵の配置。
- 見つけてもらうための物も一緒に作る: `plugin.json` の `brief` と `usage`、`README.md`、`example.flix`、`categories.json`（Core）、`related.json`、`bin/fge guide` の 1 行（入れ方だけ）。
- **AI での小さい試し**: 新しい会話に「棚を 1 つと、まわりの小物」を頼む。プラグインは先に入れておく。型の誤りの回数と、最初につまずいた所だけを見て、口を直す。

**`scatter` の結果（2026-12-26）**

- 遺跡の石の計算をプラグインに置き換えた。配置の hash は前と同じ。輪郭の点の始まる位置が変わったので画素は変わったが、見た目の質は同じ。
- テスト: 遺跡 54 件、全プラグインの併用 557 件とも合格。ブラウザで作る時間は合計 1.5 秒（置き換える前は 1.4 秒）。1 コマの CPU は 3.9〜4.0 ms。
- `shape-grammar` は、この遺跡では使う所が無かった。作るなら、建物か棚を主役にした場面を先に決める。
- まだの物: AI での小さい試し、`outlineOf` の輪郭を 2D の画面で使う例の確認。

### 段階 2　`grid-level`

- 段階 0 の間取りを置き換え、洞窟の例を足す。見つけてもらうための物は段階 1 と同じ。
- 200 個の seed で、`check` が空、部屋の数が指定どおり、洞窟の床が盤の 25% 以上になるまで直す（割合は案）。
- **AI での小さい試し**: 「歩ける洞窟を 1 つ」を頼み、段階 1 と同じ所を見る。

### 段階 3　画風を変えて 2 本目

- 同じプラグインで、画風もジャンルも違うゲームをもう 1 本作る。例: ドット絵と立体の光を合わせた村。
- 2 本で同じコードになった所だけを、4.4 の候補からプラグインに上げる。
- 2 本とも使わなかった引数は消す。

### 段階 4　AI にゲームを作らせて確かめる

- `plugins/README.md` の手順に従う。新しい会話で、独立したゲームを 2 本以上作らせる。用途と画風を変え、プラグインの名前は教えない。`rpg-starter` は読ませない。
- プラグインが無い版でも、同じモデル・設定・時間枠・お題で作らせる。
- **合格の条件**: プラグインを自分で見つけ、入れて、歩ける場面になる。別の手段で要件を満たした場合も記録する。
- かかった時間、型の誤りの回数、画面は記録するだけにする。2 本では差がばらつきか判断できない。
- 届かない時は、最初につまずいた所を 1 つ直して新しい会話でやり直す。

## 7. 検査

| 守ること | 確かめ方 |
|---|---|
| 同じ seed なら同じ結果 | 単体テスト。ブラウザ版とも配置の hash を比べる |
| 必要な場所へ全部行ける | 200 個の seed で `GridLevel.check` が空。洞窟は必ずつながるので、床の割合と部屋の数も見る |
| 部品がはみ出さない・隙間がない | `Split`・`Repeat`・`Faces`・`buildRows` の体積・面積の合計を元の箱と比べる |
| 1 階の窓を増やしても、2 階の部品の seed が変わらない | `shape-grammar` の単体テスト 1 本 |
| 見える壁に当たり、見えない壁が無い | `Scene3dCheck.check`。階ごとに `start` を変えて呼ぶ。`MultiMesh3d` で描く物は対象外なので、当たりを付けた物だけを `MultiMesh3d.toInstances` で渡す。屋外の外周の箱は結果から外す |
| 浮き・めり込み・画面端の切れ・主役の隠れ | キャラの目線の絵を数枚見る。ウィンドウを開かずに GPU で撮る |
| プラグインの置き方と併用 | `bin/fge plugin check`、`bash testdata/plugin-composition/check.sh templates/game-starter-3d` |

## 8. 危険と決め事

- **セーブの後に世界が変わる。** seed だけを保存すると、プラグインを直した後に同じ seed から違う間取りが出る。遊びの途中を保存するゲームでは、できた間取りを保存する。seed だけでよいのは、毎回作り直すゲームだけ。README に書く。
- **関数や引数が増えすぎる。** 見本の都合を全部入れると AI が使えなくなる。段階 3 で使わなかった引数を消す。
- **どのゲームも同じ見た目になる。** `example.flix` には色と質感を入れず、灰色の箱で示す。
- **Flix で遅い。** 見本は配列を書き換えて作っている。`List` と `Map` で書き直すと遅くなり得るので、段階 0 で先に測る。
- **見本の計算をそのまま移すと読めない。** 見本は短く詰めて書いてある。式と条件だけを取り出し、名前を付け直して書く。
- **エンジンの版。** `plugin.json` の `engine` には、使う API が全部入った最初の版を書く。

## 9. 決めてほしいこと

1. 段階 0 を「斜め見下ろしの地下遺跡」で始めてよいか。
2. プラグインを `shape-grammar`・`scatter`・`grid-level` の 3 個に絞ってよいか。
