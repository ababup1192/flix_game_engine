# check-fix-hints 第 2 版 レビュー 2（設計のレビュー役・読むだけ・2026-12-07）

点数: **80 / 100**（review1 の 8 つの穴にはほぼ全部答えた。残る減点は、終盤の計画 S3 が D へ渡した件（checkres の形）が丸ごと入っていないことと、testdata に選んだ本物のログが「use 漏れ」ではないこと、NameTable が pub しか持たないこと）

## ① review1 の指摘の直り（実物で確かめた）

| review1 の穴 | 第 2 版 | 実物との突き合わせ | 判定 |
|---|---|---|---|
| 1 根をファイルごと・前の行は残す・ファイルをまたぐ連鎖・use 漏れの Mod 畳み・予約語の根を先に | §3-1〜5 | ログはファイル名順 → 行順（wg.log で確認）。leadIndex の方針は §3-5 で残す | 直った。ただし use 漏れの畳みは実ログで破れる（③ 穴 2） |
| 2 予約語は名前の位置だけ・前 2 行・`/* */` は名指さない・正しい .flix 全行で 0 件 | §4 | `reservedPatterns`（`before '語'`・`'語' is a keyword`）は今のまま信じる、で筋が通る | 直った。誤報しうる形が 3 つ残る（③ 穴 4） |
| 3 近い名前の前に完全一致・長さで閾値・Mod なしは src だけ・表の置き方 | §5 | `Exact` は pub・`sameIdent` は非 pub（names.go:96）は合う。**`identOf` は `^pub` の宣言しか拾わない**（names.go:99）ので src の表に非 pub は無い | 分岐は良い。§5-2/5-3 と Mod なしの探索が前提ごと崩れる（③ 穴 3） |
| 4 全文へ戻る口・rune・tip を 120 字以内 | §2 `--at`・rune 2,500 | 120 字を超える tip は `Math.`（160）だけでなく `Float64.`（140）・`E2136`（163）・`E6794`（139）の 4 本 | 方針は直った。直す本数の書き漏れ（小） |
| 5 decltip を根の位置へ | §8 | `decltip.errorLocation` は最初の位置（decltip.go:29）。launcher.Check が `--json` の根を渡す形で足りる | 直った |
| 6 hook の扱い | §7 見送りを明記 | flixwork・flixedit は `FirstErrorBlock`＋`Prescribe` | 直った |
| 7 当たりの正しさ・具体の定義・実走は参考 | §10 | — | 直った |
| 8 表の鍵・ログの上限 | §5・§9（20 本） | — | 直った |
| testdata | §1 webgpu_v2＋再現 4 本 | webgpu_v2 は**ゲームではない**（③ 穴 2） | 半分 |

## ② S3 から D へ渡した件（engine-bench-s3.md §2.1・§2.2・notes「第 3 版」）

| 渡した件 | 第 2 版 | 判定 |
|---|---|---|
| Report を checkres（docs/check-results.md・code/level/status/where/fix.hint/msg）の 1 件の並びで持つ・3 つ目の形を作らない | **無い**。`grep checkres` 0 件。§2 の Report は独自の形（根・ファイルごとの件・畳んだ組・処方箋）、§8 の `--json` の形も書いていない | 入っていない（重い） |
| P1 の「止めた規則の表」も同じ形・持ち主は D | 無い | 入っていない |
| pub-no-caller の直し方を remove-dead（呼び手が中にも無い）と make-private（中にある）に分ける | 無い | 入っていない |
| 未使用 def（`Unused definition`）の処方箋は D | §6 の 7 本に key はある。tip の中身は無い（RPG 168→171 の二段直しを止めるなら「`bin/fge refactor remove-dead`」と書く所） | 半分 |

checkres は engine の中でなく別リポ（`github.com/ababup1192/flixlint/go/checkres`、cmd_check.go:10・px/check.go:18）にあり、**表に無い code は出さない（テストが止める）**。D が checkres に乗るなら、check の code（例 `check.parse`・`check.resolve.E2136`・`check.reserved`・`check.use-missing`）を flixlint の表へ足す**別リポの変更**が要る。§9 の「go の道具の変更」にこれが無い。

## ③ 新しい穴

### 1. checkres の形が無い（重い・②の続き）
- 決めること: Report の 1 件 = checkres の 1 件（code・level=gate・status=fail・where={file,line}・fix.hint・msg=本文の 1 文）。根・畳みはその上の summary（`top`・`next` に当たる）として持つか、`where.cells` のように件数を持たせるか。
- `--json` は checkres の `check.summary` と同じ頭にする（E と P1・P2 が同じ読み手を使える）。
- flixlint の code 表へ足す件を §9 に書き、人の承認の範囲（別リポ）に入れる。

### 2. testdata の webgpu_v2 は「use 漏れ」ではなく「依存が丸ごと読めていない」（重い）
- 中身（ANSI を除いて数えた）: E2136 771・E2916 307 のほか、**E1803 `Undefined Java class 'fge.webgpu.WebGpu'` 19・E3138 `Undefined use` 23・E5512 Orphaned module 1**。フォルダは flix.toml の無い engine の中の bench（`mod V2Post { use ShaderDoc.{…} }`、`use fge::` を書かない形）。原因は 1 つ（engine のパッケージとクラスが読めていない）。
- §3-4 の「Mod ごとに 1 行」で畳むと **54 個の Mod**（Scene3d 277・Vec3 97・Color 77・Room 90 …）になり、12 件・2,500 rune を超え、しかも 54 行とも「`use fge::{X}` を足せ」と的外れを言う。§3-4 の「数行に畳まれる見込み」は外れ。
- 直し: 2 段目の畳みを足す。「api の Mod の未定義が k 個（例 5）以上 or E1803（Java のクラス）・E3138（use 先が無い）が同時に出る」→ 1 行「依存（engine の package・lib）が読めていない疑い。`flix.toml`・`bin/fge deps`… を確かめる」＋上位 3 Mod。`use fge::{X}` は Mod が 1〜数個の時だけ。
- testdata の役も分ける: webgpu_v2 は「依存が読めない」の見本。ゲームの use 漏れ（Mod 1〜3 個）は、予約語の 4 本と同じく実装の担当が小さく再現して置く（java 1 本の中で済む）。
- engine 自身の `make check`（Makefile:128 も explain-error を呼ぶ）では `use fge::` の案内は誤り。engine の中か（`isEngineRepo`）で文を変える、か engine の中では use 漏れの文を出さない、と書く。

### 3. NameTable は pub しか持たない（中〜重い）
- `identOf` の `declIdentRe` が `^pub\s+…`（names.go:99）。src の走査（flixdecl）が非 pub を読んでも Name にならない。§1 の「src の走査は非 pub も読む」「pub の印を足す」は、印を足す前に**非 pub を表へ入れる改修**が要る。
- それをすると `fge guide`・lookup など NameTable の今の使い手の結果に非 pub が混ざる。`Name.Pub bool` を足し、今の使い手は pub だけに絞る（既定は今と同じ）と §9 に書く。doclookup の既存テスト（names_test・realnames_test・recall_test）を不変の確かめに挙げる。
- Mod なしの `Undefined name 'beatOf'` は大半がローカル変数で、表を直しても当たらない。「src に同名の非 pub の def があれば出す・無ければ何も出さない」で足りる（今の書き方のまま無理に近い名前を出さない）。

### 4. 予約語の位置判定で誤報しうる形（中）
§4 の 0 件テストが拾うはずだが、規則の段階で外しておく方が早い:
- 後ろが `:` → `true :: acc`（cons の `::`）。`:` の次が `:` なら除く。
- 後ろが `=` → `==`・`=>`（`(acc, true) =>` など）。次の字が `=`・`>` なら除く。
- `case X(` の直後 → `case Some(true) =>` はリテラルのパターンで束縛ではない。`true`・`false`・`null` のようなリテラルの語は位置を問わず名指さない。

### 5. 小さな点
- 失敗ログの連番保存は launcher.Check だけの道。Makefile:128（engine の check）は保存しない、で良いなら一言。
- §11 の「`--at` か `show`」は `--at` で良い（`show` は refactor の口と取り違える）。
- `Unused definition` の tip は「pub を外した後に出るなら `bin/fge refactor remove-dead <Mod.名前>`」と書く（② の二段直し）。
- 配る AGENTS（agents-pack/AGENTS.core.md）へ足す案は無い。減点なし。

## ④ 採点

| 観点 | 点 | 一言 |
|---|---|---|
| 事実の裏付け | 15/20 | ログの並び・hook・全文ログの残りは確かめた。webgpu_v2 の素性と NameTable の pub だけの件を落とした |
| 根の選び方 | 16/20 | ファイルごと・前の行・ファイルまたぎは良い。use 漏れの畳みが実ログで 54 行になる |
| 予約語の名指し | 13/15 | 名前の位置＋0 件の測りで筋が通った。`::`・`==`/`=>`・`case Some(true)` を先に外す |
| 近い名前 | 11/15 | 完全一致の分岐と閾値は良い。非 pub が表に無いので §5-2/5-3 が立たない |
| 出力の形・上限・S3 との形 | 9/15 | `--at`・rune・decltip は良い。checkres の形が無く、`--json` の形も未定 |
| 測り・合否 | 9/10 | 決定的 3 つは良い。testdata の役の分け（依存が読めない・use 漏れ）が要る |
| D / E の分け目・範囲 | 5/5 | 純関数・`--json`・`--at` だけ先に、で E と重ならない |
| 引き継ぎ（S3 から D へ） | 2/0 加点なし・内訳は上 | S3 から渡した 4 件（checkres・P1 の表の持ち主・pub-no-caller の分け・未使用 def の tip）は「出力の形」の −6 に数えた |
| 計 | **78 + 2 = 80** | `Unused definition` の key だけは入っているので 2 点を足した |

## 直す順（推し）
1. Report を checkres の並びに（code の一覧・flixlint の表へ足す件を §9 へ）。pub-no-caller の分けと `Unused definition` の tip を §6 に。
2. use 漏れの畳みに 2 段目（Mod が多い・E1803・E3138 → 依存が読めない 1 行）。webgpu_v2 はその見本、ゲームの use 漏れは再現で別に。engine の中では `use fge::` と言わない。
3. NameTable に非 pub を `Pub` の印つきで入れ、今の使い手は pub に絞る（既存テストで不変を確かめる）。予約語の位置判定から `::`・`==`/`=>`・リテラルの語を外す。

直せば 88〜90 の見込み。
