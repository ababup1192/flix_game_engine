# plugin-generic.md レビュー 1（2026-12-07）

点数: **66 / 100**（80 点未満。下の「80〜90 点にする直し方」を当てる）

確かめ方: スパイク b・c1・c2・d1・d2・e1・e2 の `src/`（e1・e2 は書きかけを読んだだけ）・`plugins/*/`・engine は `bin/fge refactor search|show|outline --cached` と docs/api-digest/engine_world.md。java・go・make は流していない。

## 点の内訳

| 軸 | 点 | 一言 |
|---|---|---|
| 選びと数え（engine に同じ物が無いか含む） | 11 / 20 | 本数はおおむね本当。ただ「engine に今ある物」の欄が 3 個とも外れている |
| スパイクの形に合う API | 14 / 25 | rng・text-tilemap は形が近い。menu の `step` は音を鳴らす「動いた」を返さず、e1・e2 の書き方を置き換えられない |
| 大きさ・名前 | 12 / 20 | 3 個とも見込みが大きい（要る物は rng 25 行前後・menu 40 行前後）。名前はおおむね業界の語 |
| 届け方 | 12 / 15 | `plugin list`・guide の自動の案内（pluginhint）に載る。flix-docs が `Math.Random` を勧めている所が残る |
| 段・検証の抜け | 17 / 20 | 1 個ずつ・plugin check・使い捨てのゲームは良い。組み合わせ（text-tilemap × grid-move、rng × save）の確かめが無い |

## 直すべき所（重い順）

1. **engine に種つきの乱数がもうある（`Hash01`）。計画の表は `RandomUtil` だけを挙げている。**
   `Hash01.at(index, channel)`・`indexOf(key, n)`・`pickBy(key, xs)`（src/engine_world/Hash01.flix:16-40・api-digest engine_world.md:1642）は状態を持たない決定的な乱数。スパイクも **c1・d1・e1 の 3/7 が使っている**（c1 Battle.flix:56・d1 Pad.flix:32-36 の `mod Dice` は `Hash01.at(dice, 17)` に番号を足すだけ・e1 Battle.flix:134）。足りないのは「番号を 1 つずつ進める流れ（stream）」の薄い層だけ。`rng` は Hash01 の上か LCG かを決め、`pick` は `Hash01.pickBy` と役割を重ねない。表の右欄と「先に確かめる」を事実に直す（もう確かめた結果として書く）。

2. **文字の地図の土台も engine にある（`Grid.cellsOfRows`・`Grid.dimsOfRows`）。計画は「無い」と書いている。**
   Grid.flix:43・50（api-digest:1616-1618）。c1 Maps.flix:44・87 と e2 Maps が使っている。text-tilemap はこれを使い、自前の行ほどきを書かない。また dimsOfRows は「一番長い行を cols とし短い行はそこで終わる」約束で、e1 Maps.flix:36-39 も `padRight` で埋める。計画の「長さがそろわない行は Result で誤り」は engine の約束とも e1 とも逆なので、どちらにするかを決めて書く（推し: 埋める字を引数で渡し、誤りにするのは表に無い字だけ）。

3. **menu の API がスパイクの形に合わない。**
   (a) 7 本とも、カーソルが動いた時に音を鳴らす（c2 Pad.flix:13 は `(Int32, Bool)` で「動いたか」を返す・e1 Battle.flix:80-81・e2 Battle.flix:116-119・d2 Play.flix:302）。`step(...): (Stack, Option[Picked])` では「動いた」「根の窓で取り消した（店を閉じる）」が取れない。戻りを `enum MenuEvent { Moved, Picked(..), Back, Closed, Idle }` のような形にする。
   (b) 窓の重なりは e1・e2 とも Phase の enum（`Phase.Spells(i)` → 戻ると `Command(1)` へ）で、層ごとに「何の並びか」を持つ。`Stack` を `Stack[k]`（k = ゲームの層の型）にしないと、ゲームは結局 Phase の enum を別に持ち、置き換えにならない。
   (c) d2 Battle.flix:108-110 は 2×2 のコマンド窓（上下で 2 つ飛ぶ）。1 列だけなら「1 列だけ」と書くか `cols` を持たせる。
   (d) 動かす本体は `UiMenu.moveCursor(delta, count, cursor)`（UiMenu.flix:144-147・UiStore を使わない純粋関数）と同じ 1 行。`clampIndex`・`scrollOffset`・`highlightPlacement` も純粋関数。「UiMenu は UiStore の木が前提」は半分しか当たっていないので、計画の表と README の 1 行を直し、中でこれらを呼ぶ。

4. **大きさが要る物より大きい。**
   rng: スパイクが使った口は `next`（0〜1 の小数）・`between`（両端含む整数）・`chance`（小数の割合）の 3 本（e2 Rng.flix 22 行・d2 Dice.flix 18 行）。`shuffle` は 0/7・`pick` は Hash01.pickBy がある。60〜90 → 30〜50 行に。
   menu: 置き換える物は各スパイク 1〜6 行（b Pad.flix:25-29・e2 Battle.flix:115-120 の `menu`）×数か所。120〜180 行は「窓の重なり」の見込みで膨らんでいる。直し 3 の形で 50〜90 行に。
   text-tilemap: Maps の 144〜249 行の大半は Tile の enum・絵の名前・町の人・出入り口でゲームの物（e1 Maps.flix:54-103・104-191）。プラグインが減らすのは 20〜40 行（e1 Maps.flix:36-52 の levelOf・charAt・c1 Maps.flix:36-48 の charAt・find）。「測り」の今の値も「Maps 全部」ではなくこの部分で取る。
   （細かい事: 「今の 5 個は 91〜418 行」は src+test で 89〜416 行。）

5. **text-tilemap と grid-move をつなぐ向きが逆。**
   grid-move の口は `tryStep(canEnter: Grid.Cell -> Bool, ...)`・`push(solid: Grid.Cell -> Bool, ...)`（plugins/grid-move/src/Plugin/GridMove.flix:21・50）。計画は「canEnter へ渡せる形（isSolid(cell)）を返す」で、そのまま渡すと逆になる。`canEnterOf(map, isWalkable)`・`solidOf(map, isSolid)` の 2 本を返す形にし、使い捨てのゲームで実際に 2 つを組んで歩く flow を 1 本通す（段の合格線に足す）。

6. **表の字の型が Doc の形に合わない。**
   `legend: Map[Char, t]` は c2 RpgDoc.flix:189・d1 MapsDoc.flix:81-83 の「JSON の `tiles` の鍵（文字列）→ 値」とも、e1 Maps.flix:54-78 の `match` で字を引き表に無い字は場所ごとの壁にする形とも合わない。`Char -> Option[t]`（関数）と「表に無い字の既定」を受ける形の方が両方を包める。Map 版は Doc から作る近道として 1 本足すだけでよい。

7. **rng の「セーブで同じ結果」は主張だけで、確かめる段が無い。**
   スパイクは種をセーブしていない（e2・d2 SaveData・c2 Save に seed 無し）。c1 World.flix:98・d1 Play.flix:59 は読み込み時に経験値と金から種を作り直している。e2 Rng の種は Int64 で、JSON の数（小数）へそのまま入れると 2^53 を超えて丸まる。save プラグインと組んで「保存 → 読む → 同じ目」のテストを 1 本足すか、種を Int32（Hash01 の番号）にする。

8. **届け方: 道具の出力から届くかを、当たる語で決めておく。**
   guide には summary に語が当たると最後に `plugin add` を 1 行足す仕組みがある（go/internal/doclookup/pluginhint.go:14-48・上限 3 件）。なので「各分野の行を足す」より、summary に引かれる語（乱数・種・メニュー・カーソル・地図・文字）を先に決める方が確か。`grid-pick` の summary にもう「カーソル」があり、`guide カーソル` で両方出る — 分け方を 1 行書く。
   また agents-pack/skills/flix-docs/SKILL.md:91 と reference.md:91 が「乱数は `Math.Random`」と勧めている。ここを直さないと担当は rng に届かない（AGENTS.core.md ではないので足してよい範囲）。agents-pack/guide/ui.md にはメニューのカーソルの行が無く、7 本とも UiMenu.moveCursor を使わなかった。menu の案内もそこへ。

## 良い所

- スパイク 7 本の自作を数えて、RPG だけの物（戦闘・店）・ゲーム側の物（Pad・音）を外す線引きがはっきりしている。セーブ・台詞のように他の計画が持つ物も重ねていない。
- 1 個 1 コミット・plugin check → 使い捨てのゲームで check・test → 案内の順、java を 1 人に絞る段取りは今の 5 個の流儀（plugins/README.md）どおり。
- 「engine に同じ物があれば作らず guide で案内するだけ」という逃げ道を最初から書いている（ただし確かめはこのレビューで済んだ — 直し 1・2・3d）。

## 80〜90 点にする直し方（まとめ）

1. 表の右欄を事実に直す: 乱数 = `Hash01`（3/7 が使用）・地図 = `Grid.cellsOfRows`/`dimsOfRows`（2/7 が使用）・カーソル = `UiMenu.moveCursor` 他の純粋関数（0/7 が使用）。「足りないのは何か」を 1 行ずつ書く。
2. 3 個の API をスパイクの呼びに合わせて書き直す: rng は `next`・`between`・`chance` の 3 本＋種の型（Int32 か文字列で保存）、menu は `Stack[k]` と `MenuEvent`（Moved・Picked・Back・Closed）、text-tilemap は `Char -> Option[t]`＋既定・埋める字・`canEnterOf`/`solidOf`。
3. 行数の見込みを 30〜50・50〜90・60〜100 に下げ、「測り」の今の値を「プラグインが減らす部分」の行数で取り直す。
4. 合格線に組み合わせを足す: 使い捨てのゲーム 1 本で text-tilemap → grid-move の歩き、rng → save の保存と読み直しで同じ目、menu の重なり（戻ると親の位置に戻る）を flow で確かめる。
5. 届け方に summary の語の一覧・flix-docs の `Math.Random` の行の直し・guide ui.md へ 1 行を足す。
6. 案: menu は「UiMenu の純粋関数を案内するだけ」で足りないかを先に 1 段で決める（足りないのが `MenuEvent` と `Stack[k]` だけなら、プラグインの値打ちは小さい）。
