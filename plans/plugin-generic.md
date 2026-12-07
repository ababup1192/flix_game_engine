# スパイクが毎回自前で書いた汎用の物（第 2 版）

2026-12-07・第 2 版（review1 66 点への直し・人の決め「menu は保留」を反映）・計画だけ（未着手）。第 1 版は plugin-generic.v1.md。

## 第 2 版で変わった所

review1 で、第 1 版の 3 個のうち 2 個は**土台がもう engine にある**と分かった（確かめ済み）。

| 第 1 版の案 | engine にある物 | スパイクの使い方 |
|---|---|---|
| `rng`（種つきの乱数） | `Hash01.at(index, channel)`・`indexOf(key, n)`・`pickBy(key, xs)`（同じ鍵なら毎回同じ。engine_world/Hash01.flix） | c1・d1・e1 の 3/7 が使った。残り 4/7 は自前の LCG（e2 Rng 22 行・d2 Dice 18 行）か Math.Random |
| `text-tilemap`（文字の地図） | `Grid.cellsOfRows(rows)`・`Grid.dimsOfRows(rows)`（短い行はそのまま受ける約束） | c1・e2 が使った。プラグインで減るのは 20〜40 行で、Maps.flix の大半（144〜249 行）はゲームの物 |
| `menu` | （`UiMenu.moveCursor` と同じ 1 行） | **人の決めで保留**: 窓の重なりは 7 本ともゲームの `Phase` の enum で書き、困った跡が無い。重ね方は半分が見た目の決め |

→ 足りないのは**部品ではなく、届く道**。自前で書いた担当は Hash01・cellsOfRows を知らなかった。
しかも flix-docs が逆の所へ向けている: `.claude/skills/flix-docs/SKILL.md:91`・`reference.md:91` は「乱数は `Math.Random`」（flow の再生・セーブで結果がそろわない）。

## 打ち手（プラグインは作らない・案内を直す）

1. **flix-docs の乱数の行を直す**（SKILL.md:91・reference.md:91）: 「遊びの結果に効く乱数は `Hash01`（鍵 = ターン数・敵の番号など。flow の再生とセーブで同じ目）。`Math.Random` は結果に効かない飾り（粒の散り）だけ」。
2. **guide の行を 2 本足す**（agents-pack/guide/ の当たる節。AGENTS.core.md には足さない）:
   - 「戦闘の命中・落とす物など、決まった乱数」→ `Hash01.indexOf({index = ターン, channel = 何の目}, n)`・`pickBy`（`bin/fge api Hash01`）
   - 「文字の行で地図を書く（1 字 1 マス）」→ `Grid.cellsOfRows`・`dimsOfRows`（`bin/fge api Grid`）
   - 語は担当が `guide` で引く語に合わせる（乱数・ランダム・seed・地図・マップ・tile）。`pluginhint.go` の自動の案内と同じ語の当たり方を見て決める。
3. **plugin list の README の「決めなかった候補」に menu を足す**（理由: 窓の重なりはゲームの enum・カーソルの本体は 1 行。長い一覧の巻き取り・選べない項目が要るゲームが出たら小さく作る）。

## 段（小さい・1 人・go のテストだけ）

1. 上の 3 つを書く。
2. `cd go && go test ./internal/agentdocs/ ./internal/doclookup/`（guide の節・引きの記録に当たるテスト）。
3. `bin/fge guide 乱数`・`bin/fge guide 地図` で新しい行が出るのを見る。
4. コミット（門を通す）→ main。

## 測り（次のスパイク）

- Hash01・cellsOfRows を使った本数（今 3/7・2/7）と、自前の LCG・地図の読みを書いた行数。
- **それでも自前で書くなら**、その時に薄いプラグイン（rng は next・between・chance の 3 口で 30〜50 行・e2 の Int64 の種を JSON に入れる時の丸めに注意）を作る。

## 入れない物

- 新しいプラグイン 3 個（上の理由）。menu の窓の重なり（人の決め）。
- Pad（ゲームの Controls・KeysDoc と組）・音（plans/starter-sound.md）・talk（別の計画）。

## 規模

案内の文 5〜8 行。engine の .flix・スターター・plugins は触らない。

## 足した打ち手（2026-12-07・人の了承「2 人で始める」）

4. **save に値 ⇔ JSON の例を添える**（e1 の直読みの大半が `Json.J…` の作り方探しだったため）:
   - `plugins/save` の `usage`・README に、`JsonCodec`（`expectObject`・`expectString` など）で読む形と、JSON を組む形の 5〜10 行の例。既にテストに codec の例があれば、それを指す 1 行で足りる。
   - `bin/fge api Json` が関係ない行（診断の toJson など）を返す件は、go の api の引きの直しになるので、この段では `api JsonCodec` へ向ける案内の行を guide に足すだけにする（api の直しは別の計画）。
