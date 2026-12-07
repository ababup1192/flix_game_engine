# plans/starter-sound.md のレビュー 1（2026-12-07・opus・読むだけ）

## 点数: 68 / 100

| 軸 | 点 | ひとこと |
|---|---|---|
| 鳴らし方が今の engine で書けるか | 14 / 20 | 口はある（`App.withAudio`・`App.withSustained`・`Sfx.collect`・`Loop.collect`）。ただ 2D の出来事（tapAt）が World の差に出ない・3D の「跳ぶ・着地」が無い |
| WAV をコミットする判断と周り | 11 / 20 | 置くのは筋が良い。ただ dist・gallery-sounds・web-pages-stage が atelier/ と音をどう扱うかを見ていない |
| 見本とスターターを同じに保つ形 | 12 / 20 | 台本の一致だけで、WAV が台本と合っているかは `--check` では見られない（主張が誤り） |
| 段の順・抜け（門・案内・test-select） | 15 / 20 | gates.json の input・snd-example の段 4 と案内の行が二重・3D の出来事を担当任せ |
| 決まり・規模 | 16 / 20 | 触るテンプレ 2 つ・engine の .flix を触らない・AGENTS.core.md に足さない、は守れている |

## 直すべき所（重い順）

1. **2D の「タップで se_ok」は withAudio で鳴らせない。** `withAudio` は前後の World しか見ない（src/engine_world/App.flix:416-419）が、`Controls.tapAt` は窓の外を押すと `w` をそのまま返す（templates/game-starter/src/Controls.flix:32-39）。World に出る出来事は `World.begin`（表紙 → 遊び。World.flix:85-90）・`askQuit`・`answerQuit` だけ。→ 「表紙から遊びへ進んだ（`isTitle` が真から偽になった）→ se_ok」「askQuit → se_blip」のように World の差で書ける物へ替える。
2. **3D に「跳ぶ・着地」は無い。** `World.walked` は縦の速さ 0 で `moveAndSlide` を呼ぶだけ（game-starter-3d/src/World.flix:140-154）で、ジャンプは無い。担当に選ばせず計画で決める。2D と同じ `begin` → se_ok・`askQuit` → se_blip にすれば、Sound.flix とテストが 2 つのスターターでほぼ同じ形になる（足音なら `steps` の整数を跨いだ時も使えるが、音が 1 つ増える）。
3. **「WAV が台本と合っているかは `--check` で見る」は誤り。** `--check` は鳴らして検査するだけで WAV を書かず、置いてある WAV と比べない（go/internal/snd/run.go:29-30・138）。台本だけ直して WAV を書き直し忘れても緑になる。→ go のテスト 1 本で「見本を build した WAV のバイト == 2 つのスターターの atelier/ の WAV」まで見る（`write_chip` の譜面はメモリだけ・star.go:10 なので、temp へ build して比べられる）。台本の一致テストもこの 1 本に入れれば、別のテストは要らない。
4. **atelier/ の WAV は配る道に乗らない。** `DIST_INCLUDE ?= assets,project.json`（mk/game.mk:175）で dist は atelier/ を入れず、`gallery-sounds` も `assets/sfx`・`assets/bgm` しか見ない（mk/game.mk:230・238）。`web-pages-stage` は sounds が 1 本でもあると止まる（bin/web-pages-stage.sh:54-66）。新しいゲームが最初から「dist で音が鳴らない・web 公開で止まる」になる。→ 計画で決める: (a) 置き場を `assets/sfx`・`assets/bgm` にする（retro3d-horror-starter は assets/sfx/*.wav をコミット済み。ただ snd の target は assets/ を拒む・spec.go:106 ので、build は atelier/ へ書いて人が写す形になり手が増える）か、(b) atelier/ のまま、README と docs/dist.md に「配る前に Studio で assets/ へ採用」を 1 行・web-pages-stage の止めは自作の音なので `AUDIO=ok` と書く。(b) が小さい。
5. **test-select が拾わない。** 一致テストは go/internal/snd に置くが、gates.json の go のテストの input は go/ 側の prefix だけ。スターターの `art/sound.snd.star`・`atelier/` だけ直した時に流れない。→ gates.json の該当の行に `templates/game-starter/art/`・`templates/game-starter/atelier/`（3D も）を足す段を書く。
6. **snd-example の段 4 と「案内」が同じ行を 2 回直す。** time-audio.md の 19 行目（「効果音・曲を作る・直す」）と 20 行目（「作った音を鳴らす」）を、snd-example で 1 回・starter-sound で 1 回書き換える。1 本にまとめるなら最後の形を 1 回で決めて、片方の段から外す。
7. **型の名前が engine の mod と重なって読める。** 「音の名前の型（`Sfx` と `Loop`）」は engine の effect `Sfx[s]`・`Loop[s]`（src/engine_world/Sfx.flix・Loop.flix）と同じ名前。ゲーム側の enum は `Sound.Se`・`Sound.Bgm` のように別の名前を計画に書く。`withAudio` に渡す形も、App の w は `Resources.With`（Resources.flix:10）なので `ws -> Sound.events(ws#before#world, ws#after#world)` の 1 行と書いておく（e2 は `Resources.read` を入れ子にして迷った: spike/e2/src/Game.flix:26-27）。
8. **曲の口の名前を書く。** 「withAudio ではない方」は `App.withSustained` + `Loop.collect`（App.flix:425-431・Loop.flix:27-36）。docs/audio.md:93-128 の形。volume の値（e1 0.6・d2 0.55）も決めておく。
9. **se_blip の使い道。** 2D の案では se_blip を鳴らす所が無い。sounds に載せて鳴らさないなら、使い道（askQuit）を決めるか、台本から外す（見本と同じバイトにする縛りとぶつかるので、使い道を決める方が良い）。
10. **見本の頭のコメントがスターターでは半分ずれる。** 「project.json に手で書く」はスターターでは済んでいる。同じバイトの縛りのままなら、コメントを「足す時は」の書き方にする（snd-example の段 1 の文を合わせて直す）。

小さい物: WAV の約 420 KB のうち 407 KB が bgm_field。`rate` を 22050 にすれば半分ほどになる（新しいゲームごとの最初のコミットに毎回入る）。README か AGENTS.local.md かは README に決める（AGENTS.local.md は画風などゲームごとの決めの置き場）。

## 良い所

- engine の .flix を触らずに書ける範囲に絞れている。足りない口を作らず、今の `withAudio`・`withSustained`・`Sfx.collect`・`Loop.collect` で全部書ける。
- 「入れない物」（遊びを増やさない・場面ごとの曲・他のテンプレ）がはっきりしていて、規模が読める。
- 画素の確かめの段で「差が出たら止める」を書いている。音だけなので差 0 の見込みも正しい。

## 80〜90 点にする直し方

1. 鳴らす出来事を 2D・3D とも `begin` → se_ok・`askQuit` → se_blip に決め、曲は `App.withSustained`（`Loop.collect`）で起動から bgm_field を流す、と書く（直す所 1・2・8・9）。
2. 一致の確かめを「見本を temp へ build した WAV が 2 つのスターターの WAV とバイトで同じ・台本も同じ」の go のテスト 1 本にし、gates.json の input に 2 つのスターターの art/・atelier/ を足す（直す所 3・5）。
3. 配る道（dist・web-pages-stage・gallery-sounds）の扱いを (b) で 1 段足す（直す所 4）。
4. time-audio.md の行を snd-example と合わせて 1 回で書く形にする（直す所 6）。
