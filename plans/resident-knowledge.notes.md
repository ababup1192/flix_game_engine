# 常に文脈へ置く知識の損得（測り）

測るだけの担当のメモ。置く候補 A〜D の字数・トークン・減る手・差し引き。元の数は `plans/` 外の scratchpad（cnt.json・calls.json・rep.json）。

## 段 1: D の口の数え方と結果

- 数えた物: `templates/game-starter`・`game-starter-3d`・`~/Desktop/engine-bench/spike/{a,b,c1,c2,d1,d2,e1,e2,f1,f2}`・`flix/rpg`・`flix/platformer` の src の .flix（14 本）。ゲームごとに「使ったか（0/1）」。`Mod.name(` の呼びを数えた（`use fge::{…}` の別名や、括弧なしのパイプ渡しは拾えない）。
- 偏り: 14 本のうち 12 本が RPG（spike 10・rpg 1、spike は同じ MINI-SPEC）。RPG でない物は platformer と雛形 2 本だけ（雛形は小さい）。「半分以上」は RPG に引かれている。下の表の右は RPG でない 3 本の内訳。
- 雛形が既に呼ぶ物（`App.game`・`DocRow.*`・`ZStack.*` など 14/14 の 60 余り）は、ゲームを書く担当が調べに行かないので D から外した。
- D の上位（使った本数 / 14、うち RPG でない 3 本）:

| 口 | 本数 | 非 RPG |
|---|---|---|
| Vector.foldLeft | 13 | 2 |
| Color.hex・DocSpec.colorOf | 12 | 2 |
| List.filter・List.find・List.flatMap・Float64.max | 12 | 2 |
| PxSprite.drawQuad・Int32.max/min・List.length・List.reverse | 11 | 1〜2 |
| PxSprite.sizeOf・Vector.nth・Option.flatMap・Int32.fromString・Map.get・JsonCodec.intOr・expectObject・TextDraw.centeredAt・App.addOutput・Float64.min | 10 | 0〜3 |
| DocJson.parse・Grid.cellCenterOf・Render.textTinted・TextDraw.width・Option.isEmpty/nonEmpty・List.nth | 9 | 0〜1 |
| Grid.neighborOf・Curve.ease・Vec2.lerp・Log.warn・String.replace | 8 | 0〜1 |

- 外した物: Yarn・YarnRunner・SaveManager・SaveFormat・GridMove・Plugin.*（RPG かプラグイン）。

## 段 2: 下書き（字数は実測）

### A 雛形の骨組みの地図（844 字・約 425 トークン）

```
## 雛形の骨組み（どの雛形も同じ。全文は読まず、替える所だけ開く）
2D（game-starter）: src/ に Main（起動だけ・触らない）・Game（App.game に system・view・Doc 行を束ねる。場面・出力を足す所）・World（Screen・Session・Quit・Press の型と initial・step。ゲームの状態はここ）・Controls（入力 → World。Doc の読み込み loadDocs）・Res（Doc とアトラスの束。Doc を足すと defaults・docRows・型の欄に 1 行ずつ）・View（World → In → 描く部品。frame が入口）・ZOrder（Layer と z の帯）・Sound（Se・Bgm・cuesOf・bgmOf）。src/doc/ に GameDoc・KeysDoc・ThemeDoc（1 つ = Rec + Doc + file + defaults + spec）と DocRow（束ねる口。触らない）。src/dev/ は Starts（開始地点）・Shots（絵の名前）・E2e・DevHooks・DocSchemas。lint/rules.flix は層の規則と許す所の表。test/ は雛形の World 前提なので作り替えるなら先に git rm。
3D（game-starter-3d）: 2D の骨組みに足して Hero（主人公の glb と動き）・Level（箱の当たりと地形）・OrbitCamera・SceneView（Scene3d の組み）・Shapes（形）・doc/LookDoc・PlacesDoc・WalkDoc。座標は左手系・Y 上・1 単位 = 1 m。
替える順: World の型 → Res（Doc 追加）→ Controls → View → Game（束ねる）→ Sound → dev/Starts・Shots → test。
```

### B Doc の欄の書き方（531 字・約 207 トークン）

```
## Doc の欄（値は直書きせず Doc へ。1 つの Doc = src/doc/XxxDoc.flix）
型 `Rec = { 欄 = 型 }` を enum Doc(Rec) で包み、spec で欄を宣言する。欄 1 つ:
DocField.float("heroSpeed", r -> r#heroSpeed, (v, r) -> { heroSpeed = v | r }) |> DocField.range(0.0, 600.0) |> DocField.label("主人公の速さ") |> DocField.group("tuning")
種類: float・int・text・hex（Color）・textList・bool ほか。DocSpec.make("名前", List#{ 欄… })。色は DocSpec.colorOf(spec, rec, key): Option[Color]。
足す手順: XxxDoc.flix を GameDoc.flix のコピーで作る → Res の型・defaults・docRows に 1 行 → assets/*.json を置く → bin/fge task doc-schema。
```

### C View が受けてよい物の決まり（333 字・約 180 トークン）

```
## View の決まり（lint view-no-world・rule-to-view）
- View の部品（View*.flix の関数）は World.World を引数に取らない。入口の View.frame が View.inputOf で In（要る値だけの record）を組んで渡す。
- 規則の側（World・Controls 以外の計算）は View を呼ばない。大きさ・並び・z は規則の側のファイルに置き、View がそれを呼ぶ。
- View は Controls を呼ばない。入力が決めた値は World に置き、View は In で受ける。
- 許す所は lint/rules.flix の allowIn（理由つき）にだけ足す。
```

### D よく使う口の型（1531 字・約 535 トークン）

```
## よく使う口（型。Flix 標準は引数の順に注意）
Option.getWithDefault(既定, o)・Option.map(f, o)・Option.flatMap(f, o)・Option.nonEmpty(o)・Option.isEmpty(o)（isSome・orElse は無い）
List.map(f, l)・List.filter(f, l)・List.find(f, l): Option・List.flatMap(f, l)・List.exists(f, l)・List.foldLeft(f, 初期値, l)・List.length(l)・List.reverse(l)・List.nth(i, l): Option・List.range(a, b)・List.sortBy(f, l)
Map.get(key, m): Option・Map.getWithDefault(key, 既定, m)・Vector.nth(i, v): Option・Vector.foldLeft(f, 初期値, v)
String.replace(src = 古, dst = 新, s)・String.length(s)・String.takeLeft(n, s)・Int32.fromString(s): Option・Int32.toString(n)・Int32.toFloat64(n)・Int32.min/max(a, b)・Float64.min/max/floor/round(…)
Result.flatMap(f, r)・Result.mapErr(f, r)
Color.hex("#rrggbb"): Option[Color]・Vec2.lerp(a, b, t): Vec2・Curve.ease(Ease, 0〜1 の進み): Float64・Num.clamp(lo, hi, x)
Grid.cellCenterOf(tileSize, cell): Vec2・Grid.neighborOf(cell, Dir4): Cell
PxSprite.drawQuad(doc, baked, texture, sprite, frame, at, flipX, scale, z): List[PlacedItem]・PxSprite.sizeOf(doc, sprite, frame, scale): Option[Vec2]（当たり・並べる間隔は絵から取る）・PxSpriteDoc.clipFrameAt(doc, sprite, clip, 秒): Option[コマ名]
Render.textTinted(文, fontAtlas, size, tint, z): Item・Render.textWrapped(…)・TextDraw.width(文, atlas, size): Float64・TextDraw.centeredAt(…)
JsonCodec.intOr / floatOr / boolOr / stringOr(key, 既定, obj)・JsonCodec.expectObject(json): Option[Map]・JsonCodec.decodeList(decodeEntry, json): Option[List]・DocJson.parse(s): Option[Json]
App.addOutput(output, app)（セーブなどを実機のフレーム後に 1 回書く）・Resources.liftOutput(output)・Log.warn(行)
```

トークンは ASCII 0.3・日本語 0.9 トークン/字で見積もった。4 本の合計 約 3,240 字・約 1,350 トークン。
既に常駐している `AGENTS.md`（約 21,000 字）に「骨組みの形」が 2 行あるが、ファイルの地図は無いので A は重ならない。

## 段 3: 減る手（記録: f1h・f2h は 12-07 の第 2 回。比べに e2・d2）

数え方: 各記録（main と subagents）の tool_use を id で重複除去し、調べる手（`fge api|guide|refactor|module`、engine の docs・ソースの cat/grep/sed、雛形の src と lint/rules.flix の cat、skill・rules の cat）を 1 つずつ手で A〜D・X・E に分けた。表の数は「その手を含む応答の数」。
X = 除外なので減らない（Yarn・Plugin.Save・GridMove・novel・UiDialog）。E = A〜D のどれでもない（絵・音・colorgate・pixel-art skill・flix-docs skill・snd-ops）。

| 記録 | 応答 | A | B | C | D | X | E |
|---|---|---|---|---|---|---|---|
| f1h | 140 | 7 | 1 | 2 | 3 | 13 | 11 |
| f2h | 70 | 1 | 1 | 2 | 4 | 7 | 3 |
| e2 | 171 | 7 | 2 | 1 | 5 | 7 | 10 |
| d2 | 155 | 6 | 0 | 2 | 8 | 9 | 12 |

応答の数は main と subagents の合計（f1h は絵・音の subagent が入る）。1 手あたりの道具の実行時間は 0.1〜1 秒で、5〜10 秒は応答 1 回分の待ちの見立て。
調べる手の合計: f1h 37・f2h 18・e2 32・d2 37（計 124 手）のうち、除外 X は 13・7・7・9（計 36 手、全体の 29%）、E は 11・3・10・12（計 36 手）。A〜D だけで f1h 13・f2h 8・e2 15・d2 16。

## 段 4: 損得

前提: 85 応答・1 応答の基底 9 万トークン・5〜10 秒。置く分 = トークン × 85。減る分 = 減る応答数 × 9 万。
「見込み」は A と D は調べた手の半分（A は雛形の中身を結局読む手が残る・D は表に無い口が残る）、B は 8 割、C は全部が要らなくなるとした。

| 候補 | 字数 | トークン | 置く分（キャッシュ読み） | 減る手 f1・f2 の平均（e2・d2 を入れた 4 本平均） | 見込みで減る分 | 差し引き（見込み） | 時間（見込み） | 判定 |
|---|---|---|---|---|---|---|---|---|
| A 骨組みの地図 | 844 | 425 | 36,000 | 4.0（5.3） | 18 万（2.0 応答） | 約 14 万の得 | 10〜20 秒 | 得 |
| B Doc の欄 | 531 | 207 | 17,600 | 1.0（1.0） | 7.2 万（0.8 応答） | 約 5.4 万の得 | 4〜8 秒 | 得（小さい） |
| C View の決まり | 333 | 180 | 15,300 | 2.0（1.8） | 18 万（2.0 応答） | 約 16 万の得 | 10〜20 秒 | 得 |
| D 口の型 | 1,531 | 535 | 45,500 | 3.5（5.0） | 15.8 万（1.75 応答） | 約 11 万の得 | 9〜18 秒 | 得（偏りあり） |
| 全部 | 3,239 | 1,347 | 114,500 | 10.5（13.0） | 約 64 万（約 6.5 応答） | 約 47.5 万の得 | 33〜66 秒 | 得 |

読み方:

- 置く分は 4 本で 1 応答の基底（9 万）より少し多いだけ。1 手でも減れば元が取れる。損になる候補は無い。
- 上限（全部の手が要らなくなる）なら f1・f2 平均で A 36 万・B 9 万・C 18 万・D 31.5 万。ここまでは行かない。
- 調べた手の結果は以後の応答ごとに文脈で読み直される。A の手（雛形の src を丸ごと cat）の結果は f1h で約 5.3 万字・e2 約 5.9 万字・d2 約 6.1 万字。これが以後の応答ごとに読まれる分は上の「減る分」に含めていない（上乗せ）。A の手の結果を残りの応答数で重みづけた読み直しは、概算で 100 万〜300 万トークン（main と subagent の応答をまとめた上限値）。置く 3.6 万より 1 桁大きい。
- 弱い所: D は 14 本のうち RPG が 12 本で、RPG でない 3 本では使う本数が半分以下の口が多い。ジャンルが違うゲームでは D の得は下がる。A・C は雛形が決める物で、ジャンルによらない（3D は A に 1 行足した分しか重ならない）。
- 別の山: 除外 X（RPG・プラグイン）は 36 手、E（絵・音・skill）は 36 手で、A〜D の 52 手と同じ大きさ。プラグインの口と、絵・音の手順の早見は、今回の置く対象の外。
- 除外した物に当たった手が多いのは f1h（13）と d2（9）。Yarn と Plugin の調べは、置いても減らない。
