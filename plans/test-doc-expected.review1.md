# test-doc-expected レビュー 1（読むだけ・java/go/make/flix は回していない）

点数: **72 / 100**

診断（defaults と出荷 JSON が混ざっている・RPG だけ loadDocs）は正しく、規則 A を本線にする向きも良い。
ただ、担当が止められた後に打つ 1 手（fixture の作り方）を計画が取り違えていて、このままだと「止める → 直し方が重い → allowIn で逃がす」の往復を増やす。

## 確かめた事実（計画を直す根拠）

- RPG の `RpgDoc` は `pub enum Doc(Rec)`・`pub type alias Rec`（src/doc/RpgDoc.flix:58〜75）。rows（levels・weapons・items・foes）は Rec のただの List。
  → **テストは `RpgDoc.Doc.Doc({ levels = 0 :: 8 :: Nil, weapons = { id = "club", name = "こんぼう", price = 30, atk = 2 } :: Nil | RpgDoc.rec(RpgDoc.defaults()) })` で rows ごと作れる**。fromText を pub にする必要は無い。
  starter・3d の GameDoc・WalkDoc・LookDoc・KeysDoc・ThemeDoc も同じ `pub enum Doc(Rec)`。PlacesDoc は `pub enum Doc(Map[…])` で Map を渡せば作れる。
- fromText が要るのは Doc を「外から作らせない」形（非 pub の enum + pub type alias、engine-dev.md の名前の付け方 4）にした時だけ。その時も fromText（テストに JSON の字を書く）より Doc の module の `make(Rec)` か `with*` を足す方が筋（型で欄名を検査できる・JSON の綴りの写しを増やさない）。
- RPG の入力側の Doc の数（`gainExp(…, 8, …)`・`gold = 239`・`51`）は、テストが levels・weapons を自分で置けば「置いた数」になり、問題ごと消える。計画はこの効き目を書いていない。
- templates/game-starter/lint/rules.flix:20 は「規則の本文はテンプレートどうしで同じ」と書いている。2 本だけ test-shipped-doc を足すとこの文が嘘になる。
- 3d の TestLevel.docs は `HeadlessLoad.handle(Controls.loadDocs)`（名前で渡す形）。計画は calls に数えられると書くが確かめた記録が無い。

## 観点ごと

1. **規則 A は原因に効くか**: 効く（RPG の 2 か所のうち TestRules.res は本物の違反）。しかし
   - 「rows が要る Doc は fromText 系の口で・pub でなければ足す」は誤り。上のとおり record 更新で rows も作れる。直し方は 1 通り「`X.Doc.Doc({ 欄 = … | X.rec(X.defaults()) })`。rows も同じ形で List を置く」に寄せる。作れない Doc（非 pub の enum）だけ「Doc の module に `make(Rec)` を足す」。
   - hint 1 行に**形そのもの**を入れる（今の文案は「defaults を record 更新」と言うだけで、RpgDoc の rows が空なのを見た担当は「rows は置けない」と読む）。例: 「規則のテストは出荷 JSON を読まない。`X.Doc.Doc({ weapons = {…} :: Nil | X.rec(X.defaults()) })` のように rows もテストが置く。出荷物の検査なら TestShipped*.flix へ移す（quality-assurance）」。
   - quality-assurance の「公開 API と本物の構築関数を通す。テスト用に内部の状態を手で組まない」（51 行付近）と、Doc を record 更新で組むことがぶつかって読める。「Doc はテストの入力なので組んでよい（World・状態は組まない）」と 1 行つなぐ。
   - 抜け道: 止められた担当が `RpgDoc.load(RpgDoc.path())` を直に呼べば何もせず通る。callee の集合を増やすより「test/ の def が `X.path()` か `*.load` か `Controls.loadDocs` を呼ぶ」の 3 本にするか、flixlint の Facts に効果（Fs.FileRead）が取れるなら「test の def が Fs.FileRead を持つ」で見るのが漏れにくい（Facts に効果があるかは flixlint 側を確かめる）。
2. **出荷物の釘と allowIn の範囲**: 釘（地図の大きさ・敵の数・コマンドの数）を出荷 JSON で見るのは正しい。ただ allowIn は def 単位なので、`res()` を TestContent と TestRules で共有する手伝い 1 本を allowIn すると規則のテストまで通る。さらに starter が出荷時点で allowIn 3〜5 行を持つと「allowIn は普通に書く物」と担当が学ぶ。
   → **ファイルで分ける**のを推す: 「`test/TestShipped*.flix`（と既存の橋渡しファイル TestStarts・TestGame）だけ出荷物を読んでよい」を rules.flix の「このゲームの表」に置き、allowIn は使わない。決めきれない点 1 はこれで閉じる。TestContent は改名を案内（ゲームから見える Mod 名ではないので決まりに触れない）。
3. **文のそろえ**: 範囲は正しい（直すのは game-starter・game-starter-3d だけ、他 4 本は一覧のみ）。AGENTS.core.md を変えない判断も合う。直す所:
   - 1 節の文の「期待値はその Doc の欄を読む式」と、3 節の見本 `Some(60.0)`（テストが置いた 60.0 を直に書く）が食い違う。「テストが同じ本体で置いた数は直に書いてよい。defaults の数は欄を読む式」と分けて書く。
   - skill 71〜75 行「入力も期待値も直接書いた具体値」は「Doc に出さない数は」と範囲を付ける（計画どおり）。88 行もそれで合う。
   - rules.flix:17 の注と :20「本文はテンプレートどうしで同じ」を、2 本だけ先に進めた旨へ書き換える（他 4 本の一覧はここか docs に）。
4. **B を「知らせ」に留める**: 賛成。むしろ今回は入れない（A の効き目を測ってからの二の矢）で良い。誤検知 6/14・導いた数 25 の誤案内を見れば止める規則にはできない。flixlint 本体の拡張も go の新しい検査も相談事項なので、計画の本線から外して「相談の候補」に送る。
5. **測り方**: 1 本ずつでは決められない（同じ頼み文でも担当の振れが大きい）。(1) 打ち手なしは既存の RPG の記録が 1 本目の標本として使えるので、新しく流すのは (2) を 2 本にする方が安い。加えて
   - 写しから `.git`・NOTES.md・plans など消したテストの文面が残る所を除く（TestRules の頭の注「期待値は出荷している Doc の値を直に書く」を担当が読むと結果が汚れる）。
   - 写しの lint/rules.flix へ規則 A を手で入れる手順を書く（ゲームの rules.flix は写しなので templates を直しても入らない）。
   - 指標 2（JSON を 3 か所動かして落ちる数）は、担当が **defaults の数**を直に写した場合（`expected = 24 + 7` を defaults から写す）を拾えない。指標 1 は「出荷 JSON の数」だけでなく「defaults の数・テストが置いた数」と照らして (a) を数える。
6. **決まり**: AGENTS.core.md 不変・layers.json 例外なし・Mod 名不変・rpg-starter を読ませない、は守れている。門を弱める所も無い。ただ allowIn 前提の設計は「止める物を理由 1 行で開ける」ので、上の 2 のファイル分けで門の強さを保つ。

## 直すべき上位 3 つ

1. fixture の作り口を「Doc の record 更新で rows も置く（`X.Doc.Doc({ 欄 = … | X.rec(X.defaults()) })`）」に直し、fromText 案を消す。作れない Doc だけ `make(Rec)` を足す。hint 1 行にこの形を入れ、skill の「内部の状態を手で組まない」と 1 行でつなぐ。
2. 出荷物を読んでよい所を allowIn ではなく「TestShipped*.flix と橋渡しのファイル」で決め、`X.load(X.path())` の直呼びも同じ規則で拾う。
3. 測りは (2) を 2 本・写しからテストの文面の残り（.git・注・NOTES）を除く・(a) を defaults の数とも照らす。1 節の文を「テストが置いた数は直でよい」と 3 節の見本に合わせる。

## 人へ聞く点

- 既存ゲーム（engine-bench の写し）へ新しい規則を配る仕組みを作るか、templates から先だけで良いか。
- 今後の Doc を「外から作らせない」形にする方針（名前の付け方 4）とテストの fixture をどう両立させるか（Doc ごとに `make(Rec)` を pub で持つのを決まりにするか）。
