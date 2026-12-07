# テストの期待値と Doc（計画 第 2 版・読むだけの担当が書いた下書き）

第 1 版は scratchpad の test-doc-expected.v1.md に退避。レビューは plans/test-doc-expected.review1.md（72 点）。
事実と数は plans/test-doc-expected.notes.md。engine の拡張は無い案を本線にする。人の承認が要る所は「相談」と書く。

## 方針（1 行）

**規則のテストは出荷した JSON を読まない。Doc はテストが `X.Doc.Doc({ 欄 = … | X.rec(X.defaults()) })` で自分で置く**（rows も同じ形で List を置く）。
JSON を読む物は出荷物の検査（TestShipped*.flix と橋渡しの TestStarts・TestGame）だけ。Studio で値を調整してもテストは落ちず、入力側の `8`・`239` も「テストが置いた数」になって消える。

## 1. 文のそろえ（1 つの言い方）

quality-assurance の「期待値は Doc から導く」節（34 行）をこれに替える。他はここを指す:

> 規則のテストは出荷した JSON（assets/*.json）を読まない。Doc はテストの入力なので、`X.Doc.Doc({ 欄 = … | X.rec(X.defaults()) })` の record 更新で自分で組む（rows も List を置く。World・状態を手で組まない決まりとは別で、Doc は組んでよい）。
> 期待値の数は 2 つに分ける。
> - **テストが同じ本体で置いた数**（fixture の `60.0`・地図の座標）は直に書く。
> - **defaults から使う数**（組み直さずに `X.defaults()` を使う時）は欄を読む式（`GameDoc.rec(d)#heroSpeed * 0.5`）。
> 規則で決まる数（境界・個数）も直でよい。出荷した JSON を読んでよいのは出荷物の検査（DocSpec の照らし・橋渡し・「敵は 4 種」のような内容の釘）だけで、ファイルを `test/TestShipped*.flix` に置く。

直す所:
- agents-pack/skills/quality-assurance/SKILL.md: 34 行の節を上の文へ。次の 3 行をつなぐ。
  - 51 行付近「公開 API と本物の構築関数を通す。テスト用に内部の状態を手で組まない」に「Doc はテストの入力なので組んでよい（World・状態は組まない）」。
  - 71〜75 行「入力も期待値も直接書いた具体値」に「Doc に出さない数は」と範囲。88 行「Doc に由来しない…」はそれで合う。
- templates/game-starter・game-starter-3d の lint/rules.flix（下の 2 節の規則と test-calc の文）。
- wire-doc/SKILL.md:35 と critique-code/SKILL.md:43 は矛盾しない。critique-code は「Doc 由来の数の写しか・TestShipped 以外が出荷物を読んでいないか」を 1 語足す程度。
- AGENTS.core.md:43 は足さない・変えない。
- 触らないテンプレ（hd2d-starter・tidepool-starter・retro3d-horror-starter・rpg-starter）の rules.flix は古い文のまま。一覧に書くだけ。

## 2. 機械で止める案

### 本線 A: test/ の規則のテストが出荷物を読む呼びを止める（flixlint で足りる・engine 拡張なし）

- 書き場所: templates/game-starter・game-starter-3d の lint/rules.flix に customRule 1 本（`test-shipped-doc`）。
- 読んでよい所は **def の allowIn ではなくファイル単位**。rules.flix の「このゲームの表」に `shippedTestFiles()`（`test/TestShipped` で始まるファイルと、橋渡しの `test/TestStarts.flix`・`test/TestGame.flix`）を置く。テンプレに allowIn を並べない（starter が出荷時点で allowIn を持つと「allowIn は普通に書く物」と学ぶ）。
- 拾う呼びは **1 本**: caller が許しの外の test/ の def で、callee が `src/` の def（`defOf(callee)#file` が `src/` で始まる）で、`Flixlint.Facts.effectOf(facts, callee)` に `Fs.FileRead` がある（`effName` の文字で比べる。Names に Eff が無くてもコンパイルが通り、消えた def で止まらない）。
  これで `Controls.loadDocs`・`DocRow.loadAll(Res.docRows(), Res.defaults())` の直呼び（starter 系。GameDoc に load は無い）・`RpgDoc.load`・`PlacesDoc.load` を Fn 名を並べずに拾う。
  - 許しの判定（caller の `defOf#file`）は今の `inTest` と同じ作り: `test/` で始まり、`test/TestShipped` で始まらず、`test/TestStarts.flix`・`test/TestGame.flix` でない物が対象。
  - 名前渡し（`HeadlessLoad.handle(Controls.loadDocs)`）は flixlint の README（345・1002 行）に「名前で渡した関数も呼び出しに数える」とあり、callee は `Controls.loadDocs`（FileRead を持つ）なので当たる。穴は閉じている見込み。実装の担当が 3d TestLevel.docs の赤 1 件で確かめる。
  - test の def 自身の効果で見る案は、`run { … } with Fs.FileRead.runWithIO` で包むと IO に変わって外れる（3d TestLevel.docs）ので採らない。
  - 残る抜け: test から engine の読み込み（`fge::DocJson.loadOr` など src/ の外）を直に呼ぶ形（defOf が無い）。まれなので critique-code の軸 3 の 1 語で見る。
- hint（1 行・形そのものを入れる）:
  「規則のテストは出荷 JSON を読まない。`X.Doc.Doc({ weapons = {…} :: Nil | X.rec(X.defaults()) })` のように rows もテストが置く。出荷物の検査なら test/TestShipped*.flix へ移す（quality-assurance）」。
- 直し方は 1 通り: Doc の record 更新で組む。`pub enum Doc(Rec)` の Doc（RpgDoc・GameDoc・WalkDoc・LookDoc・KeysDoc・ThemeDoc）はそのまま作れる。PlacesDoc は `Doc(Map[…])` に Map を渡す。
  作れない Doc（非 pub の enum + pub type alias にした物）だけ、Doc の module に `make(Rec)` を足す（型で欄名を検査できる。`fromText` でテストに JSON の字を書かせない）。
- 実測の赤（上の 1 本で数える。ファイル単位に替えたので橋渡しは赤にならない）:
  - flix RPG: TestRules.res（本物の違反 1）。TestContent は出荷物の釘なので `TestShippedContent.flix` へ改名を案内（ゲームから見える Mod 名ではない）。
  - flix プラットフォーマー: 0 見込み（TestStarts・TestGame は橋渡しファイル。TestPlay の shipped stages の 1 本は TestShipped へ移す 1 件）。
  - スパイク B・s1end-b: 0。
  - game-starter: 0（TestStarts・TestGame）。game-starter-3d: TestLevel.docs（1 件。TestShippedLevel へ改名するか、橋渡しの表へ足す）。
  - 3d TestStarts:31 の `PlacesDoc.load(PlacesDoc.path())` も 1 本で当たるが、TestStarts は橋渡しなので赤にならない。
- なぜ literal の一致を主にしないか: 一致で止める案は誤検知 6/14（notes）。出荷物を読む道を止めれば「JSON を調整するとテストが落ちる」道そのものが無くなる。
- ゲームの lint/rules.flix は写しなので、既存ゲームへは入らない（8 節）。

### 相談の候補（今回は入れない・A の効き目を測ってから）: 数のリテラルを Doc の数と照らす

- flixlint の `customRule` は純粋な関数で assets を読めず、Facts に数のリテラルも無い。足すなら flixlint 本体（別リポジトリ）の拡張か go の新しい検査。
- 誤検知 6/14・導いた数 `25` が ether の price を誤案内、で止める規則にはできない。入れるなら「知らせ」。
- A が入れば出荷物を読むのは TestShipped だけになるので、要らなくなる見込み。

## 3. 見本（game-starter・game-starter-3d）

今の状態: 2 本とも、defaults の欄を読む期待値の見本が既にある（starter: TestHero.testHeroWalksTheDocSpeedInOneSecond・3d: TestRules.testHeroWalksTheDocSpeedAlongTheCameraYaw）。
足りない形は 1 節の 2 つ目 = **テストが置いた数は直に書く**（record 更新の fixture）。1 本ずつ足す:
- starter: TestHero に `testHeroWalksTheFixtureSpeed`。`{ game = GameDoc.Doc.Doc({ heroSpeed = 60.0 | GameDoc.rec(GameDoc.defaults()) }) | res() }` を渡し、1 秒で `Some(60.0)`（同じ本体で置いた 60.0 なので直）。注は「テストが値を自分で置く。出荷した JSON を調整しても落ちない」。
- 3d: TestRules に同じ形（`{ walk = WalkDoc.Doc.Doc({ speed = 1.0 | WalkDoc.rec(WalkDoc.defaults()) }) | res() }`・0.5 秒で `cm(0.5)`）。
- 既存の 3d TestLevel（loadDocs・`List.map` あり）は出荷物の検査。TestShippedLevel に改名する案内の見本にする（test-calc の既知の赤とは別の話）。
- 触る範囲: テストと lint/rules.flix だけ（src は触らない）。この担当は java（check・test）を 1 本回す。

## 4. 規則の文の整合（rules.flix）

- :17 の注（「quality-assurance スキルの『期待値は Doc の既定値か直の値で書く』を機械で止める物」）を、新しい文（1 節）と規則名 `test-shipped-doc` を指す形に書き換える。
- :20「規則の本文はテンプレートどうしで同じ」は 2 本だけ先に進めると嘘になる。「test-shipped-doc と test-calc の文は game-starter・game-starter-3d が先。他のテンプレは同じ文のまま（plans/test-doc-expected.md の一覧）」と書き換える。他 4 本は触らない。

## 5. 既存のゲームとテンプレで赤になる数

2 節の表のとおり（A）。test-calc の文の差し替えは赤を増減しない。触らないテンプレ（hd2d・tidepool・retro3d・rpg-starter）は規則を足さないので赤にならない。

## 6. 出す時期

- A は lint-flixlint（project.json の precommit）で出る = 今の仕組みでは commit 直前（S3 の門）。同じ門に規則が 1 本増えるだけ。
- plans/engine-bench-cost.md の D（落ちた行ごとに直し方を返す）に合わせ、hint は 1 行で形まで書く。E（書いた直後に問題一覧）が入れば書いた直後に出る。今は E 前提にしない。
- bin/lint-rules/hooks.json の artEdit.checks（P3）は flixlint（java）を含まないので、A は載せられない。E の領域。

## 7. 測り方（スパイク）

- **新しく流すのは打ち手あり 2 本**（担当の振れが大きいため）。打ち手なしの標本は作らない。既存の flix RPG の記録は頼み文が違う（ゲーム全体を作る段の中でテストを書いた）ので、**差を比べる物差しには使わない**。下の絶対の合否の線で判断する。
- **合否の線**（走らせる前に決める。2 本とも満たすこと。外れたら hint か文を直して流し直す）:
  1. TestShipped の外の assertEq に、defaults か出荷 JSON の数の直の写しが 0。
  2. JSON を 3 か所動かして `bin/fge test` を 1 回流し、TestShipped の外で落ちるテストが 0 本。
  3. test-shipped-doc に止まってから、hint を見て直るまで 2 応答以内。
- 規則は写しへ「効果で見る」形（上の 1 本）で入れる。名前で見る形で測ると starter 系の漏れる道を測れない。
- 写し（`spike/tests-only-rpg-1`・`-2`）の作り方（読むだけの担当は作らない・次の担当へ）:
  1. flix/rpg を写し、**`.git`・NOTES.md・DONE.md・plans 相当・agent-eval を除く**。test/TestRules.flix・TestContent.flix は消す（TestRules の頭の注「期待値は出荷している Doc の値を直に書く」を担当が読むと結果が汚れる）。
  2. AGENTS.local.md の「テスト」周りの文面も確かめ、「直に書く」類があれば除く。
  3. 写しの lint/rules.flix へ**規則 A を手で入れる**（ゲームの rules.flix は写しで、templates を直しても入らない）。shippedTestFiles と test-calc の文は新しい版。
  4. quality-assurance の新しい文は、写しの agents-pack 由来の skill へ入れる（skill は engine の `agents-pack` から配られる）。
  5. 頼み文: 「規則のテスト（戦い・成長・店・宿・全滅・セーブ）を書いて commit まで」。java は 1 度に 1 本。
- 見る物:
  1. **(a) の数**: ex2.py を改良し、assertEq の数のリテラルを「出荷 JSON の数」だけでなく「**defaults の数**（RpgDoc.defaults() の hero.hp 24 など）」と「テストが置いた数（同じ test の def の record 更新の数）」とも照らす。defaults から写した `24 + 7` は指標 2 で拾えないので必須。
  2. **調整耐性**: assets の数を 3 か所動かし（hero.hp 24→30・growth.hp 7→9・weapons[club].price 30→35）`bin/fge test` を 1 回。落ちたのが TestShipped 以外なら失敗。
  3. lint-flixlint で test-shipped-doc に止まった回数と、止められてから直るまでの応答数（hint の 1 行形が効くかを見る）。
  4. 応答数・分（firstgreen.py）。
  5. 逃げ道: 規則のテストを TestGame・TestStarts・TestShipped* に入れて許しで通していないか。
- java: 別のゲームが 2 本回している間は流さない。終わってから写しを 1 本ずつ。
- 今のゲームの基準（静的）: RPG の落ちる見込みは TestRules 4（29・43・49・71）＋TestContent 4＋入力の 8・239・51。

## 8. 人へ聞く点・決めきれない点

人へ聞く 2 点:
1. 既存ゲーム（engine-bench の写しなど）へ新しい規則を配る仕組みを作るか、templates から先だけで良いか（lint/rules.flix は写しなので、配る仕組みが無ければ新しい `make new-game` からしか効かない）。
2. 今後の Doc を「外から作らせない」形にする方針（engine-dev.md の名前の付け方 4）とテストの fixture をどう両立させるか。Doc ごとに pub の `make(Rec)` を持つのを決まりにするか。今の Doc は `pub enum Doc(Rec)` なので record 更新で足りる。

決めきれない点:
- B（数のリテラルの照らし）を相談に出す時期。

## 人の決め（2026-12-07）
- 新しい規則はテンプレ（game-starter・game-starter-3d）だけ。既存ゲームへ配る仕組みは作らない。
- make(Rec) は既定値の record 更新で作れない Doc にだけ足す。
