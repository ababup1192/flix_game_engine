# このゲーム固有の設計原則

（ここに、このゲームだけの原則を書く。共通の作法はエンジン側の AGENTS.core.md が
sync で AGENTS.md に入るので、重複して書かない。書いたらこのゲームのフォルダで
`make sync-agents` を打って AGENTS.md に反映する。）

例:
- 画面に文字を出さない。すべて絵と音で伝える。
- プレイヤーは死なない。失敗は時間の損だけで表す。

## 書き方の決まり（check の回し方）

- 1 つのモジュールは 1 回の Write で最後まで書き切る。モジュールを書き終えるまで `bin/fge check` しない（書きかけの間の赤は、まだ直していない他のファイルの赤が混ざるだけ）。
- World・Doc の欄・入力の欄を作り替えるなら、最初の check の前に雛形の test（`TestLevel`・`TestRules`・`TestShippedHero`・`TestShippedLevel`・`TestStarts`）を `git rm` する。雛形の World を前提にしているので直すと 1 本ずつの往復になり、緑になる直前まで赤が残る。新しい test は check が緑になってから自分の World に合わせて書く。`src/dev/render/*.flix` は消さず、World の名前を変えたら一緒に直す。
- check が落ちたら `.test-logs/check.log` の全部のエラーを見て、まとめて 1 回で直す（1 つのエラーに 1 手を使わない）。
- 書く前に避ける Flix の落とし穴:
  - 予約語は欄・変数・関数の名前に使えない: `def` `from` `run` `type` `mod` `enum` `fix` `as` `into` `spawn` `region` `project` `solve` `inject` `handler` `query` `select` `where`
  - `Option.isSome`・`orElse` は無い → `Option.nonEmpty`・`Option.isEmpty`・`Option.getWithDefault(既定, o)`
  - `Math.*`・`Float64.sqrt/sin/cos/pi/clamp` は無い → engine の `Num`（`use fge::{Num}`）: `Num.sqrt`・`Num.sin`・`Num.pi()`・`Num.clamp(lo, hi, x)`・`Num.clampInt(lo, hi, x)`
  - `Array.fill` は無い → `Array.repeat(rc, n, x)`。engine の型は mod の頭に `use fge::{名前}`（`bin/fge engine-uses` で足せる）
  - record の更新は `{ 欄 = 値 | r }`（元の record が右）。record は Eq を持てない（比べるなら 1 欄の enum で包む）
  - `///` は宣言（`def`・`type`・`enum`・`mod`）の前にだけ書く。record の欄の前・式の中のコメントは `//`
  - Python などの台本で .flix を書き出す時、文字列の値は `json.dumps(s, ensure_ascii=False)` で囲む（`"`・`\`・改行がそのまま Flix の文字列として通る）

## 状態の置き場

- 場面の値は場面の enum（`World.Screen` の case の payload）の中に・Doc と描く元は `Res` に。World の一番上の欄に足していかない。

## 雛形のファイルの地図（どこに何があるかの当たり。書き換える前の本文は読んでよい）

- `src/`: `Main`（起動だけ・触らない）・`Game`（`App.game` に system・view・Doc の行を束ねる。場面・出力を足す所）・`World`（`Screen`・`Session`・`Quit`・`Press` の型と状態）・`Controls`（入力 → World・`loadDocs`）・`Res`（Doc の束。Doc を足すと `Res` の型・`defaults`・`docRows` に 1 行ずつ）・`View`（`In`・`inputOf`・入口の `frame`・`hud`）・`SceneView`（Scene3d の組み）・`Hero`（主人公の形と歩きの姿勢）・`Level`（見える形と当たりの箱の表）・`OrbitCamera`（後ろを回るカメラ）・`Shapes`（多角形の形）・`ZOrder`・`Sound`。
- `src/doc/`: `GameDoc`・`KeysDoc`・`LookDoc`・`PlacesDoc`・`WalkDoc`（1 つ = Rec + Doc + file + defaults + spec）と `DocRow`（束ねる口・触らない）。`src/dev/`: `Starts`・`Shots`・`E2e`・`DevHooks`・`DocSchemas`・`render/`。
- 座標は Y が上・1 単位 = 1 m。替える順: World の型 → Res（Doc を足す）→ Controls → Level・Hero → SceneView・View → Game → Sound → dev の Starts・Shots → test。

## Doc の欄（値は直書きせず Doc へ。1 つの Doc = src/doc/XxxDoc.flix）

- 形は `GameDoc.flix` と同じ: `Rec = { 欄 = 型 }` を `enum Doc(Rec)` で包み、`spec()` で欄を宣言する（`file`・`defaults` も同じファイル）。
- 欄 1 つ: `DocField.float("heroSpeed", r -> r#heroSpeed, (v, r) -> { heroSpeed = v | r }) |> DocField.range(0.0, 600.0) |> DocField.label("主人公の速さ") |> DocField.group("tuning")`。
  種類は `float`・`int`・`text`・`textList`・`bool`・`hex`（Color）・`choice`。並べるのは `DocSpec.make("名前", List#{ 欄… })`。色は `DocSpec.colorOf(spec, rec, key): Option[Color]`。
- Doc を足す手順: `GameDoc.flix` を写して XxxDoc.flix を作る → `Res` の型・`defaults`・`docRows` に 1 行ずつ → `assets/*.json` を置く → `bin/fge task doc-schema`。

## View の決まり（lint の view-no-world・rule-to-view）

- View の部品（`src/View*.flix`・`*View.flix` の関数）は `World.World` を引数に取らない。入口（`View.frame`・`View.hud`）が `View.inputOf` で組んだ `In`（要る値だけの record）か、要る値だけを受ける。
- 規則の側（World など View・Controls 以外）は View を呼ばない。大きさ・並び・z の順は規則の側のファイルに置き、View がそれを呼ぶ。
- View と規則の側は Controls を呼ばない。入力が決めた値は World に置き、View は `In` で受ける。Doc を読む所は Game・Starts に置く。
- どうしても例外にするなら `lint/rules.flix` の allowIn に理由つきで足す。

## よく使う口（Flix 標準は関数を先・相手を後に渡す。無い口は `bin/fge api <名前>`）

- `List.map(f, l)`・`List.filter(f, l)`・`List.find(f, l): Option`・`List.flatMap(f, l)`・`List.exists(f, l)`・`List.foldLeft(f, 初期値, l)`・`List.length(l)`・`List.reverse(l)`・`List.nth(i, l): Option`・`List.range(a, b)`・`List.sortBy(f, l)`
- `Option.map(f, o)`・`Option.flatMap(f, o)`・`Map.get(key, m): Option`・`Map.getWithDefault(key, 既定, m)`・`Vector.nth(i, v): Option`・`Vector.foldLeft(f, 初期値, v)`・`Result.flatMap(f, r)`・`Result.mapErr(f, r)`
- `String.replace(src = 古, dst = 新, s)`・`String.length(s)`・`String.takeLeft(n, s)`・`Int32.fromString(s): Option`・`Int32.toString(n)`・`Int32.toFloat64(n)`・`Int32.min/max(a, b)`・`Float64.min/max/floor/round(…)`
- `Color.hex("#rrggbb"): Option[Color]`・`Render.textTinted(文, fontAtlas, size, tint, z): Item`・`TextDraw.width(文, atlas, size): Float64`・`TextDraw.centeredAt({…}): PlacedItem`・`Log.warn(行)`

## 絵の道

- この雛形の主役は 3D のモデル（`assets/flix_kun.bbmodel` → `flix_kun.glb`）。ドット絵（px の道具・色の門）は 3D の場面には使わない。UI やビルボードにドット絵が要る時だけ 2D 雛形の `bin/fge px build` → `bin/fge px check <sprite.json>` を使う。
- 絵を担当（サブエージェント）へ渡す時は、自分で `/pixel-art` を読まず、依頼文に「先に /pixel-art を読む（ドット絵の時だけ）」と書く。

## このゲームの画風

- 画風 A: 昼の低ポリ（面ごとに明るさをずらした多角形・太陽の影・空と霞）。色は LookDoc（assets/mygame.look.json）。主役の flix くんは緑の体と生成りの帽子・手足で、背景より明るい色で分ける。
- やらない: 絵（PNG・glb）を貼って形を作らない（形はコードの多角形 `Shapes`）。ベタ 1 色の面を作らない（`Shapes` が面ごとに明るさをずらす）。PS1 風にしたい時は look の `psx` を true にする（画面の粗さだけが替わる）。
- 層: 空 → 地面と広場（段・坂・噴水・木・小物）→ 主人公（影つき）→ 霞。時間は瞬き・歩きの手足・表紙のカメラの回りで流す。

## 骨組みの形

- 表紙（`World.Screen.Title`）から Enter かクリックで遊び（`Play`）へ進む。主人公は `Play` の中にだけいる。
- 三人称。カメラは主人公の後ろを回る（`OrbitCamera`）。クリックでマウスを取り込んで見回し、Esc で放す。壁があればカメラは手前へ寄る。
- 歩きは engine の体（`CharacterBody3d.moveAndSlide`）。当たりは `Level` の箱（坂は傾けた箱）。見える形と当たりの箱は同じ表（`Level`）から作り、場所の名前と点は Doc（`mygame.places.json`）。
- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、窓の文言は骨組みの一部。
