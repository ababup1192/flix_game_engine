# スターターに最初から音を入れる（game-starter・game-starter-3d）

2026-12-07・第 2 版（review1 68 点 → review2 82 点・review2 の残りも反映）・計画だけ（未着手）。`plans/snd-example.md`（`bin/fge snd example`）と 1 本にまとめて進める。

## なぜ

- スパイク 7 本（b・c1・c2・d1・d2・e1・e2）は**全部**が `Sound.flix` を自前で書いた（13〜57 行）。音の名前の型・World から鳴らす配線・`App.withAudio`・project.json の `sounds` を毎回組み直している。
- e1・e2 は出だしの 1〜1.2 分で、音の書き方を engine の docs・tidepool の台本・go のソースまで 6〜8 手かけて探しに行った（`plans/snd-example.md`「なぜ」）。
- 今のスターターは `project.json` の `"sounds": []` と、Game.flix の「音は docs/audio.md で足す」の 1 行のコメントだけ。
- 人の決め（12-07）: 「音は入れたいね、普通に」。

## 入れる形

新しいゲームは、作った時点で**効果音 2 つと曲 1 本が鳴っている**。足すのは台本 1 行と名前 1 つ。

| 置く物 | 中身 |
|---|---|
| `art/sound.snd.star` | `snd example` の見本と同じバイト（効果音 se_blip・se_ok、曲 bgm_field） |
| `atelier/sfx/*.wav`・`atelier/bgm/*.wav` | 見本を `bin/fge snd build` した物をコミットする（約 420 KB、うち bgm 407 KB）。AI が作った音の置き場の決まり（atelier/）のまま |
| `project.json` の `sounds` | 3 行（name と `atelier/…wav`。bgm は `"looping": true`） |
| `src/Sound.flix` | ゲーム側の音の名前の enum `Sound.Se`（Blip・Ok）・`Sound.Bgm`（Field）。engine の `Sfx[s]`・`Loop[s]` と同じ名前を避ける。World の前後から鳴らす名前を出す純粋な関数 `Sound.cuesOf({before, after})` と、今流す曲 `Sound.bgmOf(w)` |
| `src/Game.flix` | `App.withAudio(Resources.read…)` と `App.withSustained(Resources.read…)` の 2 行（App の w は `Resources.With[Res, World]` なので、World を取り出して `Sound.cuesOf`・`Sound.bgmOf` を呼ぶ。書き方は担当が docs/audio.md と `bin/fge api App` で決め、計画の段 1 の notes に貼る）（今の「音は docs/audio.md で足す」のコメントを置き換える。形は docs/audio.md 93〜128 行） |
| `test/` | 「begin で Ok が鳴る」「askQuit で Blip が鳴る」「起動から Field が流れる」の 3 本（World の値だけで決まる） |

鳴らす所は 2D・3D とも同じに決める（スターターに今ある、World が変わる出来事だけ。新しい遊びは足さない）:

| 出来事 | 音 |
|---|---|
| `begin`（始める） | se_ok |
| `askQuit`（終了の確認の窓を開く） | se_blip |
| 起動から | bgm_field を `withSustained` で流し続ける（volume 0.6） |

- タップそのものでは鳴らさない: `withAudio` は前後の World しか見ず、窓の外のタップは World を変えない（App.flix:416-419・Controls.flix:32-39）。
- 3D にジャンプは無い（World.walked は縦 0）ので、2D と同じ 2 つの出来事を使う。2 つのスターターで Sound.flix とテストがそろう。
- 窓の閉じるボタン（OS の×）で確認の窓を開いた時は World に差が出ず se_blip は鳴らない（Esc では鳴る）。今回はこのままにし、README にも書かない（気づく人がいれば別に直す）。

## 見本・WAV と腐らせない確かめ

- 台本の元は `go/internal/snd/examples/sound.snd.star`（snd-example の段 1）。頭のコメントは「音を足す時は」の書き方にし、スターターでも新しいゲームでもずれない文にする（「project.json に手で書く」は「足した音を書く」）。
- **go のテスト 1 本**（`go/internal/snd/example_test.go`）: 見本を temp へ build した WAV 3 本と、2 つのスターターの `atelier/` の WAV を比べる。台本はバイトで同じ、WAV は**長さが同じでサンプルごとの差が ±1 以下**（CI は ubuntu amd64・作るのは Mac arm64 で、Go は arm64 でだけ FMA にまとめるため 16bit の丸めで 1 ずれうる）。台本だけ直して WAV を書き直し忘れると落ちる。
- gates.json の `goReads`（go のテストが templates/ を読む時の欄）に、2 つのスターターの `art/`・`atelier/` と `"pkgs": ["snd"]` の行を 1 本足す（スターター側だけ直した時も test-select が snd のテストを流す）。

## 配る道（dist・web）

- `dist` は `assets,project.json` だけを入れ（mk/game.mk:175）、`web-pages-stage` は音があると `AUDIO=ok` を求めて止まる（web-pages-stage.sh:54-66）。
- スターターでは仕組みは変えず、README に 2 行: 「`atelier/` の音は試しの置き場。配る前に人が `assets/` へ写して採用し、sounds の path を替える」「web 公開は自作の音なら `AUDIO=ok`」。
- 新しいゲームが「dist で音が出ない」のは今の合成音すべてと同じ扱い（採用は人の判断・guide check の行）。仕組みを変えるなら別の計画。

## 案内（snd-example と 1 回でまとめて書く）

- `agents-pack/guide/time-audio.md` の 19・20 行目を 1 回で書き直す（snd-example の段 4 はこちらへ寄せる）:
  - 19 行目: 「効果音・曲を作る・直す」→ スターターなら `art/sound.snd.star` に 1 行足して `bin/fge snd build art/sound.snd.star`（無ければ `bin/fge snd example > art/sound.snd.star`）
  - 20 行目: 「作った音を鳴らす」→ `sounds` に 1 行・`Sound.Se`/`Sound.Bgm` に名前・`cuesOf`/`bgmOf` に 1 行
  - 曲の行を 1 行足す（`mus.*` → `snd.write_chip` → `op.song`。表は `bin/fge snd ops --md` の末尾）
- README の 3 行（どこに何があるか・配る前の採用・web の AUDIO=ok）。AGENTS.core.md・AGENTS.local.md には足さない。

## 段（1 つの worktree・1 人。go・java を回すのはこの担当だけ）

前提: スパイク e1・e2 が終わってから。snd-example の段 1〜3（見本・`snd example`・止まる所の文）を先に済ませる。

1. **2D**: 上の表を game-starter に入れる。`bin/fge check`・`make test` を絞って回す。
2. **画素の確かめ**: `reference/` の 4 枚を描き出して差を見る（音だけなので差は 0 のはず）。**差が出たら入れる前に止めて報告**。
3. **3D**: 同じ形を game-starter-3d へ。reference 5 枚も同じく。
4. **一致のテストと gates.json**: 上の go のテストを足し、gates.json の input を足す。`cd go && go test ./internal/snd/ -run Example`。
5. **産声**: `make new-game` で 2D・3D を 1 本ずつ作り、`bin/fge check` が OK。配線は flix のテスト 1 本で見る: `Game.app` を `App.trace` で流し、begin の後の `TraceStep#sounds` に se_ok が入る（flow には音を確かめる語が無いため）。
6. **案内**（time-audio.md の 2 行＋1 行・README）。`go test ./internal/agentdocs/ ./internal/doclookup/`。
7. コミット（門を通す）→ main へ merge・push。親が緑を 1 回自分で確かめる。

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
