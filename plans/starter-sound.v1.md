# スターターに最初から音を入れる（game-starter・game-starter-3d）

2026-12-07・計画だけ（未着手）。`plans/snd-example.md`（`bin/fge snd example`）と 1 本にまとめて進める。

## なぜ

- スパイク 7 本（b・c1・c2・d1・d2・e1・e2）は**全部**が `Sound.flix` を自前で書いた（13〜57 行）。音の名前の型・World から鳴らす配線・`App.withAudio`・project.json の `sounds` を毎回組み直している。
- e1・e2 は出だしの 1〜1.2 分で、音の書き方を engine の docs・tidepool の台本・go のソースまで 6〜8 手かけて探しに行った（`plans/snd-example.md`「なぜ」）。
- 今のスターターは `project.json` の `"sounds": []` と、Game.flix の「音は docs/audio.md で足す」の 1 行のコメントだけ。
- 人の決め（12-07）: 「音は入れたいね、普通に」。

## 入れる形

新しいゲームは、作った時点で**効果音 2 つと曲 1 本が鳴っている**。足すのは台本 1 行と名前 1 つ。

| 置く物 | 中身 |
|---|---|
| `art/sound.snd.star` | `snd example` の見本と同じ台本（効果音 se_blip・se_ok、曲 bgm_field。プチ試しで score 100） |
| `atelier/sfx/*.wav`・`atelier/bgm/*.wav` | 上を `bin/fge snd build` した物をコミットする（約 420 KB）。作った直後から鳴らすため |
| `project.json` の `sounds` | 3 行（name と `atelier/…wav`） |
| `src/Sound.flix` | 音の名前の型（`Sfx` と `Loop`。engine の型で名前を止める形は `guide time-audio` の行に合わせる）と、World の前後から鳴らす名前を出す純粋な関数 |
| `src/Game.flix` | `App.withAudio(...)` の 1 行（今のコメントの行を置き換える） |
| `test/` | 「この出来事でこの名前が鳴る」を 1〜2 本（`docs/audio.md` の withAudio の形。World の前後だけで決まる） |

鳴らす所はスターターに今ある出来事だけを使う（新しい遊びは足さない）:

- 2D: タップ（`Controls.tapAt`）で se_ok。曲 bgm_field は起動から流し続ける。
- 3D: 担当が Hero・World の今ある出来事から 1 つ選ぶ（跳ぶ・着地など）。曲は 2D と同じ。
- 曲を流し続ける口は `docs/audio.md` の「今そうであること」の道（withAudio ではない方）に従う。

## 見本との関係（腐らせない）

- 台本の元は `go/internal/snd/examples/sound.snd.star`（snd-example の段 1）。スターターの `art/sound.snd.star` は同じバイト。
- go のテスト 1 本で「2 つのスターターの `art/sound.snd.star` が見本と同じ」を確かめる（ずれたら落ちる）。
- WAV が台本と合っているかは、スターターの中で `bin/fge snd build art/sound.snd.star --check` が gate 0・lint 0 で通ることで見る（段 4）。

## 案内

- `agents-pack/guide/time-audio.md` の音の行を「スターターに音が入っている: `art/sound.snd.star` に 1 行足して `bin/fge snd build` → `sounds` に 1 行 → `Sound.flix` に名前」へ。
- スターターの `AGENTS.local.md` か README に 3 行（どこに何があるか）。AGENTS.core.md には足さない。

## 段（1 つの worktree・1 人。go・java を回すのはこの担当だけ）

前提: スパイク e1・e2 が終わってから。snd-example の段 1〜2（見本と `snd example`）を先に済ませる。

1. **2D**: 上の表を game-starter に入れる。`bin/fge check`・`make test` を絞って回す。
2. **画素の確かめ**: `reference/` の 4 枚を描き出して差を見る。音だけなので差は 0 のはず。**差が出たら入れる前に止めて報告**。
3. **3D**: 同じ形を game-starter-3d へ。reference 5 枚も同じく。
4. **産声**: `make new-game` で 2D・3D を 1 本ずつ作り、`bin/fge snd build art/sound.snd.star --check` が通る・`bin/fge check` が OK・起動して音の名前が出る（flow のログか withAudio のテスト）。
5. **案内**の 2 か所を直す。`go test ./internal/agentdocs/ ./internal/doclookup/`。
6. コミット（門を通す）→ main へ merge・push。親が緑を 1 回自分で確かめる。

## 入れない物

- スターターの遊びを増やす（音を鳴らす口実の出来事は作らない）。
- 曲を場面で替える仕組み（場面がスターターに無い）。足し方は見本の `bgm(...)` 1 行と、`Loop` の名前で足りる。
- hd2d・retro3d など他のテンプレ（触るのは 2 つのスターターだけ）。

## 測り

次のスパイクで:
- `Sound.flix` を一から書いた行数（今は 13〜57 行）が、名前を足す数行になるか。
- 出だしの音の調べ物で engine の .md・.star・.go を読んだ手（e1・e2 は 6〜8 手）が 0〜1 になるか。

## 規模

スターター 2 つで .flix 各 40〜60 行（Sound・Game の 1 行・テスト）＋台本 43 行＋WAV 3 本＋案内 4〜5 行。engine の .flix は触らない。
