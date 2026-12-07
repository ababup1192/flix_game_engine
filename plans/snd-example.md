# 音の台本の見本を道具の出力から引けるようにする（snd example）

## なぜ

スパイク e1・e2（2026-12-07）の出だし 1〜1.2 分で、2 本とも音の書き方を engine の中まで探しに行った。

- e1: engine の `docs/audio.md`・`docs/snd-ops.md` を `sed -n` で読み、`templates/tidepool-starter/art/sfx.snd.star` を cat、`write_chip|mus.mml` を engine じゅうで grep。
- e2: 同じ所を Read・cat した上で、`go/internal/snd/mus.go` と `snd_mus_test.go` まで読んだ（曲の書き方の見本が go のコメントとテストにしか無いため）。
- api の止め（apiFirst）は engine の .flix だけが相手なので、.md・.star・.go は何もせず通る。

ゲームのフォルダから届く物は `guide time-audio` の 3 行（効果音の最小形の 1 行・voices の 1 行・`snd ops`）だけで、
**曲（BGM）の台本の見本はどこからも届かない**。これまで見本だった rpg-starter の `art/bgm.snd.star` は、talk の試作で rpg-starter ごと消える。
曲の部品（`mus.*`・`snd.write_chip`）の説明は `bin/fge snd ops --md`（2.1 万字）の末尾の節にしか無い。

## プチ試し（済み・java は回していない）

e1 の出発点（d53a7c3）を scratchpad へ clone し、効果音 2 つ＋曲 1 本の台本を書いて `bin/fge snd build` を流した。
置き場: `~/Desktop/engine-bench/spike-stat/snd-try/`（台本 2 本と書けた WAV）。

| 回 | 書いた物 | 結果 |
|---|---|---|
| 1 | rpg-starter の書き方（duty 0.25・post なし）＋ `mus.bars(和音)` | 止まる: `mus.bars` は part を取る（和音の並びは渡せない） |
| 2 | 同じで `len(和音)` | 効果音は lint dc（直流）・tail、曲は gate seam（継ぎ目の音量差 6.09 dB／上限 6）で WAV を書かない |
| 3 | duty 0.5・post に `op.finish`・旋律の最後の小節を埋める | 効果音は loudness・peak の lint（-7 LUFS） |
| 4 | post に `op.normalize(lufs = -20)` を足す | **5 本とも score 100・gate 0・lint 0**（0.9 秒） |
| 5 | 同じ台本へ曲を 2 本足す（イ短調 8 小節 80bpm・ニ短調 4 小節 150bpm） | 1 行ずつの呼びで 2 本とも score 100 |

分かったこと:

- 今ある見本（rpg-starter の書き方）を写しても、検査を一発では通らない。担当は lint・gate の直しに手を取られる。
- 調え済みの 43 行（2.5k 字）の台本なら、効果音は 1 行、曲は「速さ・和音・旋律」の 1 行で増やせて、そのまま検査を通る。
- 罠: `mus.bars` に和音を渡すと止まる・旋律の最後を休みで終えると継ぎ目の gate に掛かりやすい。

## 打ち手

### 1. `bin/fge snd example [sfx|bgm]`（本体）

- 調え済みの台本（上の 4 回目の形）を標準出力へ出す。引数なしは両方入りの 1 本。`> art/sound.snd.star` でそのまま使える。
- 中身は `go/internal/snd/examples/*.snd.star` に置き `embed` で持つ。
- go のテストで、見本を実際に build して **gate 0・lint 0** を確かめる（見本が検査の閾値の変更で腐らない）。
- 台本の頭のコメントに「鳴らすまで」の 3 手（`snd build` → project.json の `sounds` に `atelier/…wav` を手で書く → `Sfx`/`Loop` と `App.withAudio`）を書く。

### 2. 案内の行を見本へ向ける

- `guide time-audio` の「効果音の台本の最小形」の行を `bin/fge snd example` へ差し替え、「曲（BGM）を台本で書く」の行を足す（`mus.chords`・`mus.mml`・`snd.write_chip`、詳しい表は `bin/fge snd ops --md` の「台本で曲を書く」）。
- `bin/fge snd`（使い方の一覧）の先頭に `snd example` を載せる。

### 3. 罠の 2 つを止まる所の文で言う（小）

- `mus.bars` に和音の並びを渡した時の文を「段 0 が文字列でない」から「part（mus.mml などの戻り）を渡す。和音の数は len(chords)」へ。
- seam の gate の文の「試す」に「旋律の最後の小節を休みで終えない」を足す。

### 入れない物

- apiFirst の止めを engine の .md・.go へ広げる: 読むなら .md は正しい行き先のこともある。見本が届けば足りるかを次のスパイクで見てから。
- game-starter に音を最初から入れる: 書く量を減らす打ち手としては筋が良いが、テンプレの中身が増え描き出しの基準にも触る。別の計画で（「書く量」の候補）。

## 置き場と門

- 触る所: `go/internal/snd/`（example.go・examples/・テスト）・`go/internal/snd/mus.go`（文）・guide の time-audio の行の元・`bin/fge snd` の使い方の文。engine の .flix は触らない（engine 拡張の相談は要らない）。
- gates.json: `go/internal/snd/`・`go/cmd_snd` は 131 行目に入っている（足す物なし）。
- 測り: 次のスパイクで、音の調べ物に engine の .md・.star・.go を読んだ回（e1・e2 は 1〜2 分で 6〜8 手）が 0〜1 になるか。

## 規模

go 150〜200 行（見本 2 本・口・テスト）＋案内の文 4〜5 行。java は回さない（`snd build` は go だけ）。

## 実装の手順（2026-12-07 に書いた・まだ着手していない）

スパイク e1・e2 が終わってから始める（走っている間に go を回すと、測りと手元の道具が混ざる）。
1 つの worktree で、1 人（sonnet）が上から順に。go を回すのはこの担当だけ。

### 決め直した所

- **見本は 1 本にする**（`[sfx|bgm]` の引数は持たない）。43 行と短く、2 本に割ると `main()` と道具の def が重なる。
  `bin/fge snd example` が 1 本を出し、効果音だけ欲しい担当は `bgm(...)` の行を消せば済む。

### 段 1: 見本と口（go/internal/snd）

1. `go/internal/snd/examples/sound.snd.star` を置く。中身は `~/Desktop/engine-bench/spike-stat/snd-try/sound.example.snd.star`（試しで score 100 だった 43 行）に、頭のコメントを足した物。
   - コメントは「音を足す時は」の 3 手だけ（スターターに置いても新しいゲームでもずれない文。plans/starter-sound.md と同じ）: 台本に 1 行 → `bin/fge snd build art/sound.snd.star` → 足した音を project.json の `sounds` に書き、`Sound.Se`/`Sound.Bgm` に名前を足す。
   - 曲の行に罠の 2 つを 1 行ずつ: 小節の数は `len(p)`（`mus.bars` は part を取る）・旋律の最後の小節を休みで終えない。
2. `go/internal/snd/example.go`: `//go:embed examples/sound.snd.star` を `exampleScript` に持たせる。
3. `run.go` の `Run` に `case "example":` を足し、`exampleScript` をそのまま出して 0 を返す。
4. `run.go` の `usage` の `snd build` の前に `snd example   調え済みの台本の見本（効果音 2・曲 1）を出す。> art/sound.snd.star で使える` を足す。
   `cmd_snd.go` の register の一覧の括弧にも `example` を足す。

### 段 2: 見本を腐らせないテスト（go/internal/snd/example_test.go）

- `TestExampleBuildsClean`: `t.TempDir()` に `art/sound.snd.star` として書き、`cmdBuild(…, engineRoot = リポジトリの根, dir, ["art/sound.snd.star", "--check"], true)` を呼ぶ。
  終了コード 0 で、JSON の中の gate も lint の fail も 0 件であることを確かめる（near・advice は許す）。
  engineRoot の取り方は同じパッケージの既存テストに合わせる（`loadRules` を呼んでいる所）。
- `TestExampleIsWhatRunPrints`: `Run(…, ["example"], …)` の出力が `exampleScript` と同じで、終了コード 0。
- 回すのは `cd go && go test ./internal/snd/ -run 'Example|Docs'` だけ。

### 段 3: 止まる所の文（小）

1. `mus.go` の `partOf`: 要素が `*starlark.List` の時だけ別の文にする。
   「`%s: 和音の並び（mus.chords の戻り）は渡せない。part（mus.mml・mus.arp などの戻り）を渡す。小節の数は len(chords)`」。
   テストは `snd_mus_test.go` に 1 本（`mus.bars(mus.chords("C | G"))` がこの文で止まる）。
2. `check.go` の `"snd.seam.level"` の fix の文に「曲なら旋律の最後の小節を休みで終えない」を足す。
   fix の文を突き合わせているテストがあれば合わせて直す（`grep -n "seam.level" go/internal/snd/*_test.go`）。

### 段 4: 案内

- time-audio.md の行は `plans/starter-sound.md` の「案内」で 1 回にまとめて書く（ここでは直さない）。
- `bin/fge snd` の使い方の一覧に `snd example` を載せるのは段 1 で済む。

### 段 5: 確かめと入れ方

- `cd go && CGO_ENABLED=0 go build -o ../bin/fge-go .` の後、手で 1 回: 空のフォルダで `bin/fge snd example > art/sound.snd.star && bin/fge snd build art/sound.snd.star` が score 100 で WAV 3 本を書く。
- `bin/fge guide time-audio` に新しい 2 行が出る。
- コミットは 1 本（門を通す。フックは飛ばさない）→ main へ merge して push。
- 親（自分）は緑の主張を 1 回自分で流して確かめる。

### 担当への依頼文に書くこと

- 日本語で返す。段 1〜5 の順。引き継ぎメモは `plans/snd-example.notes.md`（段ごとに書く）。
- java・make は回さない（go だけ）。engine の .flix は触らない。`templates/rpg-starter` は読まない。
- 報告はテストの末尾数行と、手で流した `snd build` の score の行だけ。

### 終わりの測り

次のスパイクで、出だしの音の調べ物に engine の .md・.star・.go を読んだ手（e1・e2 は 6〜8 手）が 0〜1 になるか。
