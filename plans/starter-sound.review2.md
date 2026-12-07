# plans/starter-sound.md（第 2 版）のレビュー 2（2026-12-07・opus・読むだけ）

## 点数: 82 / 100（review1 は 68）

| 軸 | 点 | ひとこと |
|---|---|---|
| 鳴らし方が今の engine で書けるか | 18 / 20 | begin → se_ok・askQuit → se_blip・withSustained で bgm に決めた。2D・3D とも World が本当に変わる。`withAudio` へ渡す 1 行と閉じるボタンの道が残り |
| WAV をコミットする判断と周り | 16 / 20 | 配る道は (b)（README に 2 行）で決めた。gallery-sounds が atelier/ を見ない点は書いていない。rate は決めていない |
| 見本とスターターを同じに保つ形 | 14 / 20 | バイト一致の go のテストにしたのは正しい向き。ただ CI（ubuntu・amd64）と手元（Mac・arm64）でバイトが揃う保証が無い |
| 段の順・抜け（門・案内・test-select） | 16 / 20 | 案内は 1 回にまとめた。gates.json の足す場所が違う・段 5 の flow の確かめが今の flow の語では書けない |
| 決まり・規模 | 18 / 20 | engine の .flix を触らない・テンプレ 2 つ・AGENTS.core.md に足さない、は守れている |

## review1 の指摘は直ったか

| # | 指摘 | 判定 | 確かめた所 |
|---|---|---|---|
| 1 | 2D のタップでは鳴らせない | 直った | 2D `Controls.update` は Esc で `World.askQuit`・Enter かクリックで `World.begin` を呼ぶ（templates/game-starter/src/Controls.flix:10-21）。`askQuit` は `quit = Asking` に、`begin` は `screen = Play` に変える（World.flix:85-90・149-151）。前後の World の差で書ける |
| 2 | 3D に跳ぶ・着地が無い | 直った | 3D も `begin(res, w)`・`askQuit(w)` が同じ形で World を変える（game-starter-3d/src/World.flix:73-76・163-165、Controls.flix:8-25）。`isTitle`・`isAskingQuit` も両方にある。3D の `begin` は res を取るが、鳴らす側は前後の World だけ見るので困らない |
| 3 | `--check` は WAV を比べない | 直った（新しい穴あり→下の 1） | 見本を temp へ build してバイトで比べる go のテスト 1 本に替えた |
| 4 | atelier/ の WAV は配る道に乗らない | ほぼ直った | (b) を選び README に 2 行。`gallery-sounds` が `assets/sfx`・`assets/bgm` しか見ない点（mk/game.mk:230・238）は README の行にも案内にも出ていない |
| 5 | test-select が拾わない | 一部 | 足す場所が違う（下の 2） |
| 6 | time-audio.md の行を 2 回直す | 直った | snd-example の段 4 も「starter-sound で 1 回」と書き替え済み |
| 7 | 型の名前の重なり・withAudio へ渡す形 | 一部 | enum は `Sound.Se`・`Sound.Bgm` に直った。`withAudio` に渡す 1 行は `App.withAudio(Sound.cuesOf…)` と「…」のまま。App の w は `Resources.With`（`{ resources, world }`・Resources.flix:10）なので、`ws -> Sound.cuesOf({ before = ws#before#world, after = ws#after#world })` と、戻りが `List[String]`（withAudio の型・App.flix:418）なので名前へ写す所までを書く。曲も `App.withSustained(Resources.read((_, w) -> Loop.collect(Sound.bgmName, () -> Sound.bgmOf(w))))` の形を 1 行で |
| 8 | 曲の口の名前・volume | 直った | `withSustained(f: w -> List[Sustain])`・`Loop.collect(nameOf, f): List[App.Sustain]`（App.flix:425-431・Loop.flix:27-36）と合う。volume 0.6 |
| 9 | se_blip の使い道 | 直った | askQuit に当てた |
| 10 | 見本の頭のコメント | 一部 | starter-sound は「足した音を書く」に直すと書いたが、snd-example の段 1 の文は今も「project.json の sounds に…手で書く」のまま（snd-example.md:79）。2 つの計画が別の文を言っている。snd-example の段 1 の側を直す |
| 小 | rate 22050 で WAV を半分に | まだ | 約 420 KB のまま。決めないなら「決めない理由」を 1 行 |
| 小 | README か AGENTS.local.md か | 直った | README（templates/game-starter/README.md・3D も有り）に決めた |

## 新しく見つけた所（重い順）

1. **バイト一致のテストが CI で落ちうる。** CI の windows.yml は ubuntu-latest（amd64）で `go test ./...`（snd を含む）を流す（.github/workflows/windows.yml:20・46-47）。WAV を作るのは手元の Mac（arm64）。Go の compiler は arm64 では `x*y+z` を FMA に融合し、amd64 では融合しないので、合成の浮動小数が 1 ulp ずれ、16bit へ丸める所で 1 LSB ずれる点が出うる。今の snd のテストは「同じ機械で何度鳴らしても同じ sha256」（snd_test.go:57）までで、別の CPU で同じバイトは確かめていない。
   → 直し方（どれか 1 つを計画で決める）: (a) 比べを「サンプルごとの差が ±1 以下・長さとヘッダは同じ」にする、(b) バイト一致は保ち、CI と同じ amd64 でも 1 回流して緑を見てから入れる段を足す（落ちたら (a)）。(a) が安全。
2. **gates.json の足す場所が違う。** 「go のテストの input」は go/ の prefix で go のパッケージを選ぶ表（gates.json:122-130 の `go`）。go のテストが templates/ の本物を読む時は `goReads` に `{ "reads": {prefixes}, "pkgs": [...] }` で書く（gates.json:138 の yarn が sound-novel-starter を読む行と同じ形）。→ `goReads` に「snd の example_test が 2 つのスターターの art/・atelier/ を読む」行を 1 本足し、`"pkgs": ["snd"]` と書く。
3. **段 5 の「flow の 1 本で begin の後に se_ok の名前が出る」は今の flow では書けない。** flow の手の語に音を問う物は無い（docs/flow.md:89・`expect` は lines・fp・world・near など）。→ flix のテストで `App.trace` を `Game.app` に流し、`TraceStep#sounds`（App.flix:942-944）に `se_ok` が入るかを見る形にする。test/ の 3 本のうち「begin で Ok」をこの形にすれば、`Sound.cuesOf` だけでなく `Game.app` の配線（withAudio の 1 行）まで確かめられる。
4. **閉じるボタンで確認の窓を開いた時は se_blip が鳴らない見込み。** 閉じるボタンは Main の `App.withCloseRequest(Resources.mapWorld(... World.askQuit ...))`（templates/game-starter/src/Main.flix）で、Runner の `noticeCloseRequest` が trace の外で `st#world` を差し替える（Runner.flix:712-721）。次のコマの before はもう Asking なので差が出ない。Esc の道（Controls.update の中）は鳴る。→ 計画の表に「Esc で開いた時（閉じるボタンでは鳴らない・スターターでは追わない）」と書いておく。直すなら engine 側なので別の計画。
5. **3D の World.flix・Controls.flix は今、別の担当が直している最中**（refactor の索引の後に直したファイルとして出る）。前提の「e1・e2 の後」に加えて、game-starter-3d を直している担当が終わってから段 3 に入る、と書く。
6. **曲の名前の写し方が未定。** `Sound.bgmOf(w)` が何を返すか（`Loop` の中で `hold` を呼ぶ Unit の関数か、`Option[Bgm]` か）を決めていない。`Loop.collect` は `Unit -> Unit \ Loop[s]` を取るので、`bgmOf` は「Loop を宣言する関数」と書く方が担当が迷わない。

## 80〜90 点にする直し方（今 82 点。90 点へ）

1. 一致のテストを「サンプルごと ±1 以下」の比べに決める（新 1）。
2. gates.json は `goReads` に `pkgs: ["snd"]` の 1 行（新 2）。
3. 段 5 を `App.trace` の `sounds` を見る flix のテストに替える（新 3）。
4. `withAudio`・`withSustained` に渡す 1 行ずつを計画に書く（review1 の 7・新 6）。
5. snd-example の段 1 のコメントの文を starter-sound と合わせる（review1 の 10）。
6. 閉じるボタンでは鳴らないこと・3D の担当待ちを 1 行ずつ（新 4・5）。
