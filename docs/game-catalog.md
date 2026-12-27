# ゲームのカタログ — 部品・ルール・素材に名前を付け、名前から直す所を引く

ゲームに出てくる物の名前をコードに持たせて、人と AI が同じ名前で話せるようにする。
「自分の予測を大きく」「礼拝堂の床 0 番を消して」「コヨーテタイムを長く」と言われたら、
`bin/fge catalog find <名前>` で、今の値と直すファイルの行が出る。

| コマンド | する事 |
|---|---|
| `bin/fge catalog build` | 一覧を書き出し、項目の絵と動く説明と、無いか古い場面を描き、`build/catalog/index.html` を作って check を流す。Dashboard のゲームのカードにもリンクが出る |
| `bin/fge catalog build <語>` | 絵と動く説明は、項目の ID に語を含む物だけを描き直す（`build 武器/Axe`）。ほかは前の絵を使う |
| `bin/fge catalog check` | 名前と絵の書き忘れ・無い物を指す値やつながり・古い一覧を止める（JVM なし） |
| `bin/fge catalog find <語>` | 名前・ID・説明で探し、値・直す所・使う所・出る画面・つながりを出す（JVM なし） |

find は、語の全部に当たる物が無い時、名前だけか説明だけに当たる物を「全部に当たる物は無い」と断って出す。
「の」と「を」で語を分け、数だけの語は番号として名前だけから探す。ページの検索も同じ規則。

ページでは、画面の絵の上の枠を押すと部品の名前が出る。「名前を写す」で、AI への頼み事にそのまま貼れる。

## 新しいゲームでは必須

この決まりのある版（0.152.0 以降）で作ったゲームは、カタログが無いと止まる。前の版で作ったゲームは、エンジンを上げても止まらない。
印は、ゲームを作った時に `.plugin-baseline.json` に入る。作ってから `src`・`assets`・project.json・flix.toml のどれかを変えるまでは止まらない（`src/dev/catalog/` だけの直しは数えない）。

| 止まる所 | 見る物 |
|---|---|
| コミット（JVM も GPU も使わない） | project.json の `tasks.catalog` と入口の関数・名前の enum が 1 つ以上ある・「スターターの見本」の説明が残っていない |
| `bin/fge lint` と `bin/fge catalog check` | 上に加えて、5 章の「止める物」の全部と、次の載せ忘れ |

載せ忘れとして止める物:

- view が描くのに、名前つきの列に入っていない描画物。背景なども `unnamed("地面", …)` に入れる。
  `App.withStaticLayer` の描画物は数えないので、列にも入れない（入れると、ほかの漏れがその数だけ隠れる）。3D の世界の中の物は数えない。
- どの画面にも、どの項目の絵にも使っていない場面。
- 測った場所に描かれていない部品（名前つきの列が、今描いている物と違う）。カメラで動く層の物は `unnamed` にする。
- どの項目にも出てこない Doc の値。数・真偽・選択肢は 1 つずつ、敵や武器の表（`"kind": "catalog"` と、行に `name`・`id`・`key` の欄がある list）は**行ごと**、
  ほかの list と map は 1 か所でよい。行は `docFact(Doc, "enemies.0.hp")`・`docFact(Doc, "enemies.slime.hp")` のように指す（表を丸ごと指しても、行を載せた事にはならない）。
  まとまり（record）を丸ごと指せば、中の欄は全部載った事になる。
  見るのは project.json の `editor.resources` のうち `role` が `material` でない物。字・色・キーの割り当てと、project.json・場面・場所の一覧は見ない。

`FGE_GPU=off` の所では絵を作れないので、`bin/fge lint` はコミットと同じ物だけを見る。
スターターを直した時は `bin/fge catalog check --required` で、新しいゲームと同じ強さで見られる。

Doc の schema の `"kind": "catalog"`（同じ種類の行を並べた JSON）とは別の物。

## 1. 名前を付ける

載せる物の種類（セクション）・分類・説明・値は、ゲームごとに自由に決める。1 つのセクションが 1 つの enum。

```flix
mod Rule {
    use fge::GameCatalog

    pub enum Kind with Eq, ToString { case HighGround, case Herb }

    instance GameCatalog.Entry[Kind] {
        pub def section(_: Kind): String = "ルール"
        pub def all(): List[Kind] = List#{Kind.HighGround, Kind.Herb}
        pub def label(k: Kind): GameCatalog.Label = match k {
            case Kind.HighGround => { name = "高台", group = "地形" }
            case Kind.Herb       => { name = "薬草", group = "補給" }
        }
    }

    /// 計算と画面の字が読む値。
    pub def amount(k: Kind): Int32 = match k {
        case Kind.HighGround => 2
        case Kind.Herb       => 12
    }

    pub def detail(k: Kind): GameCatalog.Detail =
        let value = GameCatalog.codeFact("Rule.amount", "値", "${amount(k)}");
        match k {
            case Kind.HighGround => GameCatalog.detail(GameCatalog.clip("high-ground"), "高台の上から攻撃すると、攻撃力が ${amount(k)} 上がる。")
                |> GameCatalog.withFacts(value :: Nil) |> GameCatalog.withLinks(GameCatalog.link(Hud.Part.Terrain) :: Nil)
            case Kind.Herb => GameCatalog.detail(GameCatalog.glbNode("assets/props.glb", "herb"), "HP を ${amount(k)} 回復する。") |> GameCatalog.withFacts(value :: Nil)
        }
}
```

`label` は引数を直に `match` で分ける（別の関数に任せると、書き忘れを数えられないので check が止める）。
case を足すと、`label` と `detail` に書くまでコンパイルが通らない。`all` への入れ忘れは check とコミット時の検査が止める。

**数を書き写さず、ゲームの計算が読む物と同じ物を読む**（書き写すと、片方だけ直した時にずれる）。

| 値の作り方 | 使う時 |
|---|---|
| `docFact(Doc の道, 欄)` | Doc（JSON）の欄。見出しと値は schema と Doc から毎回引く。入れ子は `a.b` |
| `codeFact(関数の名前, 見出し, 値)` | Flix に書いた数や字。**それが書いてある関数**を指す。`case` ごとの表なら、その項目の行だけを見る。`if` や Map で分けていて行を決められない時は、関数の頭の行を出してそう書く |
| `computedFact(見出し, 値)` | 計算や、動きを進めて測って出た値 |
| `fileTextFact(見出し, 道, 字)` | 素材を作るスクリプトや、同じ数が書いてある別の文。字が何行にあるかを引く |

`links` には `link(項目)`・`screenLink(場面)` を書く。片方に書けば、相手の側にも出る。

台詞・手引き・テストの中の同じ数は、書かなくてよい。項目の名前と値の数が同じ行にあれば、find が一緒に出す。

名前は一覧のためだけに置かず、**動きを分ける所でも使う**（`match` を番号ではなく `Act.Kind.Dash` で分ける）。
そうしておくと「ダッシュを速く」から、動きを決めている行へたどり着ける。

### 絵と動く説明

**どの項目にも絵が要る。** `GameCatalog.detail(絵, 説明)` の 1 つ目の引数なので、書かないとコンパイルが通らない。
「絵なし」を表す値は無い。何も写っていない絵や、動かない動く説明は check が止める。

| 絵の作り方 | 使う時 |
|---|---|
| `onScreen()` | **2D の敵・道具・弾と、画面の部品**。`NamedItems.named` で描く物を、出ている最初の画面の絵から、枠の所だけ切り出す |
| `clip(名前)`・`clipPart(名前, 範囲)` | **ルール**と、敵や道具の 2 枚目の**動き・使った時**。中身は `clips` に書く（下）。ページでは GIF になる |
| `model({ parts = …, textures = … \| GameCatalog.modelParts() })` | コードで作った立体（武器・鎧・敵）。全体が入る距離から撮る |
| `glbNode(glb の道, node)` | glb の素材。その node と子孫だけを撮る |
| `drawing(大きさ, ctx -> 描画物の列)` | コードで描く 2D。アイコン・届く升の図・表・グラフ。ゲームの字と絵が使える |
| `shot(場面)`・`shotPart(場面, 範囲)` | 場面の絵と、その一部 |
| `imageFile(道)` | 絵の素材 |

**敵・武器・道具の 1 枚目は、その物が大きく写る絵。** 動きや使った時は 2 枚目から後ろに、見出しを付けて足す。
1 枚目は一覧の小さい絵にもなる。画面全体の絵では、どの敵も同じに見える。

```flix
case Foe.Kind.Slug => GameCatalog.detail(GameCatalog.onScreen(), "のろのろ寄ってくる。")
    |> GameCatalog.withPictures(("動き", GameCatalog.clip("foe-slug")) :: Nil)
```

- `onScreen` は、重なっている物も一緒に写す。敵や道具を離して置いた場面を `withShots` に用意し、`screens` の先に書く。
- 武器のように主人公と重なる物は、HUD や選ぶ画面のアイコンを `drawing` で描く。
- 3D の敵・武器・道具は `model` か `glbNode`。

動く説明の中身は 2 通り。どちらも 20 fps・4 秒まで。**1 本で 1 つの事だけを見せる。**

```flix
    clips = List#{
        // 1/60 秒ごとに World を進める。tick は 0 から。
        GameCatalog.stepClip({ name = "high-ground", seconds = 2.0, first = () -> onHighGround(),
            next = (tick, w) -> World.step(1.0 / 60.0, if (tick == 20) World.attack(w) else w) }),
        // 入力で動くゲームは、flow の台本をそのまま流せる（mark in_a・out_a の間だけを撮る）。
        GameCatalog.flowClip("dash", "e2e/dash.flow")
    }
```

- `first` は場面の頭ではなく、**事が起きる少し前**にする。自動で遊ぶプレイヤーがあれば、起きる直前まで進めさせると、間取りや数を変えても撮り直せる。
- 画面の全部を撮ると字が小さくなる。見せたい所だけなら `clipPart`。
- 描く元と World を組にしたゲームは、`List.map(Resources.liftClip(res), clips)` で組の動く説明にする。
- flow の fps は 20 の倍数にする（60 が普通）。割り切れない fps は、再生の速さが変わるので作らない。
- **絵を描くには GPU が要る。** `FGE_GPU=off` では build が失敗する。
- `build <語>` は直している間の確かめ用。src を変えた後は他の絵が古いと数えられるので、仕上げは語を付けない `build` で全部を描き直す。
- 材質が場面の値（`Scene3d.withShaderParams`）を読むなら、`modelParts` の `shaderParams` で同じ値を渡す。渡さないと 0 で、黒くなる事がある。

## 2. 画面の部品に名前を付ける

部品の enum も同じ形で書き、view は名前つきの列を返す。

```flix
    pub def layers(ctx: App.ViewCtx, w: World): List[NamedItems.Group] =
        List#{
            NamedItems.unnamed("画面を暗くする幕", shade()),
            NamedItems.named(Hud.Part.Terrain, terrain(ctx, w)),
            NamedItems.named(Hud.Part.Log, log(ctx, w))
        }

    pub def hud(ctx: App.ViewCtx, w: World): List[Render.PlacedItem] = NamedItems.itemsOf(layers(ctx, w))
```

- 描く時も枠を測る時も `layers` を使うので、名前と絵がずれない。
- `named` 1 回が枠 1 つ。離れた 2 か所に描く物は、`named` を 2 回に分ける。
- 人が指さす単位で分ける（「装備画面」ではなく「武器枠」「共有ストック」）。
- 描く物は `named(名前, 関数(…))` の形にする。find が、その関数の行まで出す。
- 名前で呼ぶ事の無い物は `unnamed` に入れ、何かを 1 語で書く。画面のページと知らせに、数と一緒に出る。
- 範囲は画面の座標で測る。`withCamera` で動く物は枠がずれるので、`withHudView` に出す物に付ける。
  測った場所に描かれていない部品は知らせに出る。
- メニューの項目のように別の enum に持つ名前も、同じ列に混ぜられる。

`App.withUi` の画面の部品は、列に入れずに `NamedItems.withUiName` で名前を付ける。枠は並べた結果から測る。

```flix
    def view(w: World): Ui.Node[Msg] =
        Ui.panel(Ui.Surface.Window, Ui.text(Ui.Role.Body, "HP ${w#hp}")) |> NamedItems.withUiName(Hud.Part.Hp)
```

- その画面の UI に名前が 1 つも無いと、UI の描画物は全部「名前つきの列に入っていない」と数える。
- `Ui.button` と `Ui.list` の外側の部品にも付けられる。同じ画面で同じ名前は 1 回だけ使う。

## 3. 素材に名前を付ける

盤に置く口が enum だけを受け取るようにして、node の名前は 1 つの関数に集める。

```flix
    pub enum Kind with Eq, ToString { case Floor(Int32), case Torch }

    /// 並べる床の番号。ここから外した番号は、盤に出なくなる。
    pub def floors(): Vector[Int32] = Vector#{0, 1, 2}

    pub def node(k: Kind): String = match k {
        case Kind.Floor(n) => "floor_${n}"
        case Kind.Torch    => "torch"
    }
```

「0 番を消して」に答えられるよう、並べる番号の列を `codeFact` で載せる。
1 つだけ作り直せるスクリプトなら、そのやり方を説明の文に書く。

## 4. 書き出しの入口を置く

`<ゲーム>/src/dev/catalog/CatalogBook.flix`:

```flix
mod CatalogBook {
    use fge::{CatalogOut, GameCatalog, HeadlessLoad}

    def overview(): GameCatalog.Overview = {
        pitch = "どんなゲームかを 1 文で。",
        camera = GameCatalog.detail(GameCatalog.shot("main"), "斜め上から見下ろす。"),
        pacing = GameCatalog.detail(GameCatalog.clip("high-ground"), "1 人ずつの手番制。"),
        controls = GameCatalog.detail(GameCatalog.clip("dash"), "方向キーで移動、Z で決定。"),
        winCondition = GameCatalog.detail(GameCatalog.shot("won"), "最後の階から脱出する。"),
        loseCondition = GameCatalog.detail(GameCatalog.shot("dead"), "味方全員の HP が 0 になる。")
    }

    pub def write(): Unit \ IO =
        let res = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        CatalogOut.write({
            title = "ゲームの題",
            overview = overview(),
            sections = List#{ GameCatalog.section(Hud.detail), GameCatalog.section(Rule.detail) },
            screens = List#{ { name = "戦闘画面", howToOpen = "階に入ると出る", shot = "main" } },
            // 「絵と動く説明」の節の high-ground と dash。
            clips = Clips.all(res)
        }, (ctx, w) -> View.layers(ctx, w), Game.app(res))
}
```

`shot` は `App.withShots` で繋いだ場面の名前。登録に無い名前は、近い名前を添えて失敗する。
部品にまだ名前を付けていないゲームは、2 つ目の引数を `(_, _) -> Nil` にする。

`project.json` の `tasks` に 1 行足す:

```json
"catalog": { "entry": "CatalogBook.write", "about": "ゲームの一覧を build/catalog.json に書く" }
```

## 5. check が止める物・知らせる物

止める: `all` の抜け・`label` の `case _`・空の名前や分類や説明・名前を付けたのに `sections` に無い enum・
無い Doc の欄・範囲の外の値・無い関数・無い node や字・**無い絵・今のソースより古い絵・ほとんど 1 色の絵・動かない動く説明・6 MB を超える動く説明・同じセクションの別の項目と同じ絵・
どの画面にも出ていない `onScreen`・見出しの無い 2 枚目・（カタログが必須のゲームで）画面のどこにあるかを測れている物なのに、画面全体の `shot`・`clip` のままの 1 枚目**・相手の無いつながり・画面に出ているのに一覧に無い部品・
同じ ID で違う名前・何かを書いていない `unnamed`・組めない場面・一覧が `src`・`assets`・Doc より古い（最後に全部を描いた時と中身が同じファイルと、音の素材は数えない）。

知らせるだけ: 同じセクションの中で、一覧の小さい絵がほとんど同じ項目・どの画面の絵にも出ていない部品・`unnamed` にした物と数・測った場所に描かれていない部品・view が描くのに名前つきの列に入っていない数・
画面の外の枠・どの項目にも出てこない場面や Doc の欄や node・項目が 1 つだけの分類・
指した関数に無い値・名前を書いたファイルの外で 1 つも使っていないセクション・case の名前が 1 つも出てこない `all`（抜けを数えられない）。

止められない: 説明の文や絵が実際の動きと違うこと（火の揺れだけが動く GIF や、背景だけの場面も通る）・一覧に入れていないルール。
find の「使う所」は名前の字で探した候補で、型は見ていない。
