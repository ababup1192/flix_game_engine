# test-doc-expected レビュー 2（第 2 版・読むだけ・java/go/make/flix は回していない）

点数: **85 / 100**（第 1 版 72）

review1 の上位 3 つは全部入った（record 更新の fixture・ファイル単位の許し・測り 2 本と (a) を defaults とも照らす）。
残りは「止める呼びの拾い方」が starter 系の読み込みの道を漏らす所と、測りの合否の線が無い所。

## 1. hint の fixture の形は実在の型で通るか → 通る

- RpgDoc（engine-bench/flix/rpg/src/doc/RpgDoc.flix）: `pub enum Doc(Rec)`・`pub type alias Rec`・`pub def rec`・`pub def defaults`。
  `RpgDoc.Doc.Doc({ levels = 0 :: 8 :: Nil, weapons = { id = "club", name = "こんぼう", price = 30, atk = 2 } :: Nil | RpgDoc.rec(RpgDoc.defaults()) })` は型の上で組める（Weapon は 4 欄。Foe は 10 欄なので敵の fixture は長くなるが組める）。
- game-starter: `GameDoc` は `pub enum Doc(Rec)`・`Rec` に `heroSpeed = Float64`・`Res.Res` は `game = GameDoc.Doc` の record（src/Res.flix:8〜9）。`{ game = GameDoc.Doc.Doc({ heroSpeed = 60.0 | GameDoc.rec(GameDoc.defaults()) }) | res() }` は通る形。
- game-starter-3d: `WalkDoc.Rec` に `speed = Float64`・`Res` に `walk = WalkDoc.Doc`・TestRules に `res() = Res.defaults(Nil)` と `cm` がある。3 節の見本も通る形。
- 細かい所: 3 節の 3d の見本は `WalkDoc.rec(…)` と省略している。担当へ渡す文では `WalkDoc.rec(WalkDoc.defaults())` と書き切る（hint の形をそのまま写させるため）。

## 2. ファイル単位の許しと `X.load(X.path())` の拾い方は Facts で書けるか

flixlint 0.10.0 の Facts（~/.cache/fge-flixlint/0.10.0/src/src/Flixlint/Facts.flix）で確かめた:
- `Def = { fn, name, module, file, line, isPub }`・`Call = { caller, callee, line }`・`defOf(facts, fn)`・`effectOf(facts, fn): Set[Eff]`（シグネチャの効果・alias を展開）・`effName`。
- ファイル単位の許し: `defOf(caller)#file` が `test/` で始まり、`test/TestShipped` で始まらず、`test/TestStarts.flix`・`test/TestGame.flix` でない → 書ける（今の `inTest` と同じ作り）。
- 拾い方 2「callee が src/doc/ の def で名前が load か path」も書けるが、**starter 系では漏れる**:
  game-starter の `Controls.loadDocs` は `DocRow.loadAll(Res.docRows(), Res.defaults())`（src/Controls.flix:44）で、GameDoc に `load` は無い（`file()` を DocRow が読む）。
  止められた担当が `DocRow.loadAll(Res.docRows(), Res.defaults())` を test から直に呼べば、拾い方 1 にも 2 にも当たらない。
  → **拾い方を 1 本にまとめる**: 「caller が許しの外の test/ の def で、callee が src/ の def で、`effectOf(callee)` に `Fs.FileRead` がある」。
  `effName` の文字で比べれば Names に Eff が無くてもコンパイルが通る。これで `Controls.loadDocs`・`DocRow.loadAll`・`RpgDoc.load`・`PlacesDoc.load` を 1 本で拾い、Fn 名を並べる必要も、消えた def でコンパイルが止まる心配も無くなる。
  拾い方 3（test の def 自身の効果を見る）は、`run { … } with Fs.FileRead.runWithIO` で包むと IO に変わって外れる（3d TestLevel.docs がその形）ので、主にしない。
- 残る抜け: test から engine の読み込み（`fge::DocJson.loadOr` など src/ の外の def）を直に呼ぶ形。callee の defOf が無いので当たらない。担当がそこまで降りるのはまれなので、critique-code の軸 3 の 1 語で見る、で足りる。

## 3. 名前渡し（`HeadlessLoad.handle(Controls.loadDocs)`）の穴

flixlint の README（同じキャッシュの README.md:345・1002）に「名前で渡した関数も呼び出しに数える」とある。**穴は閉じている**見込み。
計画の「未確認・3d TestLevel.docs で確かめる」は残してよいが、決めきれない点からは外し、実装の担当が赤の数（3d で 1）で確かめる手順に下ろす。
上の 2 の効果で見る形にすれば、名前渡しでも callee は `Controls.loadDocs`（FileRead を持つ）なので同じく当たる。

## 4. 測りの 2 本の設計

良くなった所: 2 本・写しから .git・NOTES・注を除く・規則を写しへ手で入れる・(a) を defaults の数とも照らす。
足りない所:
- **合否の線が無い**。走らせる前に決める: 2 本とも (i) TestShipped の外の assertEq に defaults か出荷 JSON の数の直の写しが 0、(ii) JSON を 3 か所動かして TestShipped の外が 0 本落ちる、(iii) test-shipped-doc で止まった後、hint を見て直るまで 2 応答以内。どれか外れたら hint か文を直す。
- 打ち手なしの標本（既存の RPG の記録）は頼み文が違う（ゲーム全体を作る段の中で書いた）ので、差を比べる物差しには使えない。上の絶対の線で判断すると書く。
- 写し 2 本へ規則を入れる時は、上の 2 の「効果で見る」形で入れる（名前で見る形で測ると、starter 系で漏れる道を測れない）。
- RPG の写しでの担当の逃げ道を 1 つ見る項目に足す: 規則のテストを TestGame・TestStarts・TestShipped* に入れて許しで通したか（ファイル単位の許しの抜け）。
- java: いま別のゲームが 2 本回しているので、写しを流すのはそれが終わってから 1 本ずつ。

## 5. その他

- 1 節の文の「テストが同じ本体で置いた数」と「defaults から使う数」の分け方は明確で、3 節の見本と合う。review1 の食い違いは解けた。
- 4 節の rules.flix:17・:20 の書き換えも入った。決まり（AGENTS.core.md 不変・layers.json 例外なし・Mod 名不変・rpg-starter を読ませない・テンプレは 2 本だけ）は守れている。
- RPG の TestContent を TestShippedContent へ改名する案内は Mod 名の変更だが、ゲームから見える名前ではない（test の mod）。決まりには触れない。

## 残る上位 3 つ

1. 拾い方を「callee が src/ の def で effectOf に Fs.FileRead」の 1 本にする（今の名前 load・path の形は `DocRow.loadAll` の直呼びを漏らす）。
2. 測りに合否の線（直の写し 0・調整で 0 本落ち・止まってから 2 応答以内）を書き、既存の記録は差の比べに使わないと明記する。
3. 名前渡しは README で数えると確かめた旨を書き、未確認の点から外す。3d の見本は `WalkDoc.rec(WalkDoc.defaults())` まで書き切る。

## 走らせてよいか

上の 1 を直せば、実装（templates 2 本の rules.flix・テスト・skill の文）へ進んでよい。java は別のゲームの 2 本が終わってから 1 本。
写しでの測りは 2 の合否の線を書いてから。
