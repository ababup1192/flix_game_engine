# 絵・音の調べ（分類 E）の中身と打ち手

読むだけの担当のメモ。元の数は scratchpad の calls.json（tool_use を id で重複除去・main と subagents を合わせ・開始時刻順）。

## 段 1: 分ける

記録: f1h = f1/4da85e07（21:12 開始）・f2h = f2/9bc95136（21:12）・e2 = 45aca049・d2 = 7cf86486。
数え方: 前の測りは「応答」単位で 36。今回は**道具の呼び 1 回ずつ**で数えたので 84 呼び（f1h 19・f2h 8・e2 28・d2 29）。
混ぜ呼び（guide を 5 本まとめて引く・雛形の src と一緒に cat する）は E の部分があれば入れた（広め）。

| 分類 | 何を知りたかったか | f1h | f2h | e2 | d2 | 計 | 結果の字数 | 以後の応答で読み直される量（字×残り応答×0.6 の概算） |
|---|---|---|---|---|---|---|---|---|
| A 曲・譜面の書き方 | chip.json の形・write_chip・mus.mml/chords・docs/snd-ops.md の「譜面」節・go/internal/snd の test と testdata を cat | 1 | 1 | 11 | 10 | 23 | 99,773 | 約 6.2M トークン（e2・d2 が 6.05M） |
| C colorgate の場所探し・書き方 | `px check` が「art/*.colorgate.json が 0 個」で止まる→ engine を find で探し見本（tidepool）を cat→自分で書く | 5 | 0 | 5 | 9 | 19 | 11,690 | 約 0.25M（字は小さい。効くのは手数） |
| B 音の道具・手順書 | `snd ops`・`snd --help`・art/sound.snd.star を cat・docs/audio.md・snd-ops.md の見出し・lint-rules/snd.json・guide time-audio | 3 | 3 | 6 | 4 | 16 | 54,398 | 約 4.3M |
| D pixel-art skill・rules/drawing.md の通読 | SKILL.md + character/walk/background.md + drawing.md（main と担当が**二重に**読む。f1h 20 と 26） | 4 | 2 | 2 | 2 | 10 | 37,430 | 約 2.7M |
| F sprite.json・theme の書式 | sprite.json の頭 2500 字・theme.json・ThemeDoc・sprite.schema.json | 2 | 1 | 1 | 1 | 5 | 18,762 | 約 2.1M |
| G flix-docs skill・rules/flix.md | SKILL.md（8.7k 字）+ reference.md（4.6k 字）を通読 | 2 | 0 | 2 | 1 | 5 | 24,237 | 約 3.3M |
| E px の口 | `px help`・`px kinds`・`px help check` | 2 | 1 | 1 | 2 | 6 | 7,833 | 約 0.35M |

上位 5（呼び数）: A 23・C 19・B 16・F+E 11・D 10。読み直しの重さの上位: A 6.2M・B 4.3M・G 3.3M・D 2.7M・F 2.1M。

読み取れた事:
- **A はほぼ解決済み**。23 呼びのうち 21 は e2・d2（17:15・16:15 開始）で、雛形に `art/sound.snd.star`（sfx と bgm の見本）が入った commit e0cd9f900（12-07 18:08）より前。新しい f1h・f2h は A が各 1 呼び。
- 新しい 2 本（f1h・f2h）の E は 27 呼び。内訳は B 6・D 6・C 5・F 3・E 3・A 2・G 2。
- **C は f1h だけ**（f2h は `art/rpg.px.star` を使い門を自分で引かなかった）。f1h は Python で sprite.json を書き、`px check` が門 0 個で止まって、5 手で engine を find → tidepool の見本を cat → 書いた。雛形 game-starter には colorgate が無い（`templates/game-starter/art/` は sound.snd.star だけ）。`px check` の止まる文言は「--gate で指す」だけで、書き方も見本の場所も出ない。
- D は main が `/pixel-art` を読み、絵を描く担当にも読ませていて 2 回読む（f1h）。f2h は main が読んだだけ。
- G は main の初期に通読し、以後ずっと文脈に載る（f1h 平均 192 応答分残る）。
- 絵の確かめ（Read png・rounds snap・critique の brief）は f1h の担当だけで 20 呼び近く。調べ（lookup）ではなく検証そのものなので E から外した。

## 段 2・3: 打ち手

前提: 85 応答・基底 9 万・置く分 = トークン × 85（日本語 0.9・ASCII 0.3 tok/字）・減る分 = 減る手 × 9 万。「減る手」は f1h・f2h の平均（e2・d2 は雛形が古いので参考）。担当の文脈は main より小さいので、担当の中の手は 9 万で見ると過大。

| # | 打ち手 | 置き場 | トークン | 置く分 | 減る手（f1/f2 平均） | 減る分（見込み） | 差し引き | 備考 |
|---|---|---|---|---|---|---|---|---|
| 1 | `art/game.colorgate.json` を雛形に同梱（`default: game`・`from: assets/mygame.theme.json`・deny #000000・fidelity）。tidepool の物と同形 | templates/game-starter（2D のみ。3D は sprite が無い）(c) | 0 | 0 | 2.5（f1h 5・f2h 0。e2 5・d2 9） | 22 万（全部） | 約 +22 万 | `make new-game` は mygame を置換する（Makefile:1864）ので from も追随するはず（要確認）。style-interview の問 2 が fidelity を書き換える口として既にある |
| 2 | `px check` が「0 個」で止まる時の文言に、最小の gate の 6 行と「雛形の art/game.colorgate.json を写す」を出す | go/internal/px (c) | 0 | 0 | 同上（雛形の無い既存ゲームにも効く） | 同上（1 と重なる） | 1 と二重に取れない | **engine 拡張・相談が要る**。1 を先にやり、足りなければ |
| 3 | 絵の道 2 行: 「ドット絵は台本（art/*.px.star か生成スクリプト）→ `bin/fge px build`／`px check`。sprite.json の形は雛形の assets/mygame.sprite.json の先頭・`bin/fge px help`。門は art/game.colorgate.json」 | AGENTS.local.md (a)（game-starter。3D は絵が無いので 2D のみ） | 約 220 | 1.9 万 | 3（F 1.5 + E 1.5） | 見込み半分で 13.5 万 | 約 +11 万 | 汎用（2D ドット絵全般）。RPG の語は入れない |
| 4 | 絵を担当へ渡す時は、自分では `/pixel-art` を読まず、依頼文に「/pixel-art を読め」と書く（二重読みを止める） | AGENTS.local.md (a) | 約 60 | 0.5 万 | 0.9（f1h 1 回。f2h は自分で描いた） | 8 万 | 約 +7.5 万 | 文脈が長いほど効く（main の SKILL 通読 3.5k 字が約 77 応答残る）。担当に渡さない場合は効かない |
| 5 | 音 1 行: 「音は art/sound.snd.star の見本が手順。op の表は `bin/fge snd ops`。docs/snd-ops.md・docs/audio.md・go のソースは読まない（長い）」 | AGENTS.local.md (a) | 約 130 | 1.1 万 | 1（f1h の snd-ops.md 通読 28・29 と f2h の guide 5 本のうち音の分） | 見込み半分で 4.5 万 | 約 +3.4 万 | f1h の音の担当は文脈が小さい（残り 18〜89 応答）ので実際は更に小さい。曲の深い所（chip の欄）を読めなくなる副作用があるので、見本に無い事をやる時は読んで良い、と添える |
| 6 | `bin/fge guide 2d-pixel` に 1 行足す（「sprite.json の形・色の門・px の口 → 雛形の mygame.sprite.json・art/game.colorgate.json・`bin/fge px help`」） | agents-pack/guide (b) | 0（常駐しない） | 0 | 0.5（f2h は guide 2d-pixel を引いたが f1h は引かない） | 4.5 万 | 約 +4.5 万 | 3 と中身が重なる。3 を置くなら要らない |
| 7 | flix-docs の SKILL.md を要点だけにして reference.md を引く時だけ読む形にする | agents-pack/skills/flix-docs (b) | 0 | 0 | 通読 4.6k 字が減る（f1h・e2 で 2.6 応答分/本） | 約 +23 万（f1h 型の時） | 約 +20 万 | **触ってよい範囲の外（skills）。相談が要る**。AGENTS.local の落とし穴と重なる分は削れる |

触る物の範囲: 1・3・4・5 は templates/game-starter（2D）、6 は agents-pack/guide。2 は engine、7 は agents-pack/skills で相談が要る。AGENTS.core.md には足さない。

## おすすめ

1. **雛形に art/game.colorgate.json を同梱（#1）**: 置く分 0・手数を最も確実に消す（f1h 5 手）。新しいゲームでは 2D の絵を台本で作る道が必ず `px check` を通るので、ジャンルを選ばない。
2. **絵の道 2 行（#3）+ 担当へ渡す時の 1 行（#4）**: 合わせて 280 トークン（2.4 万）で 4 手前後が減る見込み。どちらも汎用（ドット絵の作り方・担当への渡し方）で、プラグイン・RPG の中身は入らない。
3. **flix-docs skill の分割（#7）**: 単独で最も大きい読み直し（3.3M）。ただし skills は触ってよい範囲の外なので、やるなら相談。A（曲・譜面）はすでに e0cd9f900 で消えているので追加は要らない。

## 道具の使い方メモ
.flix への grep は使っていない（記録は jsonl・python、docs と雛形の .star・.md・.json を grep・ls・cat）。refactor は流していない。
