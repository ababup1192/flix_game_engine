# pub-tidy-1 第 1 レビュー

読むだけ（コードは直していない・java / make / flix / go は回していない）。見た物: 計画・notes・材料 4 本・layers.json・go/internal/layers/check.go（L4 の数え方）・docs/clock.md・docs/save-compat.md・docs/physics.md・外の写し（ext-repos）・templates・bench。

## 点数: 72 / 100

| 物差し | 点 | 一言 |
|---|---|---|
| 外を壊さない確かめ | 17 / 20 | 取り込みの形まで見てあり、数も索引と合う。写しの範囲（既定の枝だけ・15 本の選び方）と、見えない利用者への手当て（手書きの移行メモ）が抜け |
| 決まり（G0）との筋 | 11 / 20 | G0 を足すのに、G6 の一部が G0 と食い違う（ViewProjection の `*Of`）・Bool の決まりに反する新しい名前がある |
| 各組の中身 | 15 / 20 | G4 の形は書ける。G2 は人の決定（read・write を残す）で前提が崩れた。G6h は範囲が半端 |
| 段とテスト | 15 / 20 | 段は 1 人で回せる形。G4 の画素の比べ方は、置き場の fpkg の入れ直しと覆う道が足りない |
| 人への問い | 14 / 20 | 推しの答えが書いていない。エンジン拡張の相談（G4 の型を足す）が問いに無い |

## 所見

### 1. 外のゲームを壊さないか

- 写し（`scratchpad/ext-repos`）は 15 本とも GitHub の origin の clone で、作業の差分 0。最新のコミットは 11-20〜12-03。**見えているのは既定の枝の先頭だけ**（手元の未 push・別の枝・15 本以外は見えない）。`fge-repos.txt` の 15 本をどう選んだかが計画に無い。
- 素の名前の取り込み: 外・templates（7 本全部）・bench・engine_full/src/full・engine_web で `use fge::Mod.{小文字の名前}` は 0、`use … => 別名` も 0。取り込みは型と Mod だけ。計画の結論どおり。
- templates の hd2d・rpg・retro3d・tidepool・sound-novel を含めて、第 1 弾の名前の使用は 0（`Grid.neighborOf` など残す側の使用は rpg にある）。debug/・spikes/・testdata/・tools/・go/ も 0。漏れは見つからなかった。
- 外の写しに出るのは配った文書だけ（cinder-lab・fge-collision-sample の AGENTS.md と agent-eval/engine.json が `Fx.touches`・`Fx.burst`・`Fx.drawAll`・`SoftRaster.renderFull`・`renderToImageCached` を名指す）。agents-pack を直せば次の配り直しで揃うので、壊れはしない。
- 索引の数（refs.tsv）は計画の表と合った（Grid・Timeline・ViewProjection・Calendar・Journey・Persp・Camera・Transform・SoftRaster・Query・Curve・Fx・ShaderEval）。

### 2. G0（多数派を決まりにする）

- 方向は妥当。ただし「合う」の判定が戻りの型と effect だけなので、`Of` が取り出す・変換する・作る・Option で取り出す、のどれかは見分けていない（naming の調べは 4 通りと言っている）。決まりの文が「取り出す・求める」と広く、`make*`・`compute*`・`get*` との境が読めない。`get*`（record の欄・Map を引くだけ）と `xOf`（引数から導く純関数）の境を 1 句で書くと効く。
- **G6e と食い違う**: G0 の `xOf` の行は「取り出せない時は `Option`」で、`ViewProjection.quarterOf`・`firstPersonOf`・`inverseOf` はまさにこの形。決まりを足した同じ弾で、決まりに合う名前を `as*` に変えるのは筋が通らない。
- `On` は 16 名中 11 で多数派が弱い。人の決定 ①（Clock.Time 版を本線）が出たので、例を `Timeline.soundsOnClock`・`Lifetime.fireOn` に寄せ、PlaybackLog の `On`（`playheadOn`）は「記録の上で」と並べて書けば足りる。

### 3. G4 SoftRaster

- Flix で書ける: `RasterExtras` は全部の欄が純粋な値（`Map.empty()`・`None`・`Nil`）なので `noExtras()` は effect なしで作れる。`{ surfaces = s | noExtras() }` の record の更新で呼べる。今の `renderToImageFull` が毎回 `freshTexWarnLog()` を作る所は `warnLog = None` で中で作る形にすれば同じ。
- **`render`（PNG）が `fontAntialias` を黙って捨てる必要は無い**: `RenderCache.writePlainPngAntialias(req, surfaces, fonts, fontAntialias, images)` が既にある。捨てるのは `warnLog`・`cache` だけにでき（RenderCache が自分で持つ）、doc の 1 行も短くなる。
- 名前: `RasterExtras`・`noExtras` はこのリポジトリの前例（`TileLayer.noTint`）に合うが、業界の語なら `RasterOptions` / `defaultRasterOptions()`（Unity の `RenderParams`・Bevy の `..default()`）。どちらでも通じるので決め手は弱い。
- 画素の比べ方: 足りない所が 2 つ。
  1. templates は置き場（`build/fpkg-store`）の fpkg を読む（release スキルの 112 行目）。**「前」を撮る前にも `make sync-engine-full`** を流し、前後で fpkg の版（ハッシュ）が違うことを記録しないと、古い fpkg 同士の比べで緑になる。
  2. game-starter 2D・3D の `render-all` が通る道は `renderPngFull` 系の一部だけ。GIF（`renderGifFonts`・`renderGifWith`・`renderGifFull`）・VideoOut（engine_full・`renderToImageCached`）・字の縁の表（`renderToImageCachedAntialias`）を通る絵が要る。描き出すだけなら直さない決まりに当たらないので、sound-novel-starter（FlowVideo が VideoOut を通る）の render-all も前後で撮る。GIF は loop-gif の手本か engine_tools の既存テストで 1 本。
- `RasterExtras` を足すのは新しい型なので、merge の調べ（#1・#8）が書いた「型を足す＝engine 拡張なので事前に相談」に当たる。問いに入れる。

### 4. G5・G6 の価値と危うさ

- G5（人の決定で入れる）: 引数の順の書き間違い。`checkOverlap` と `resolveOverlap` の形は **`(posA, shapeA, posB, shapeB)`**（計画 3 章は `(shapeA, posA, shapeB, posB)`）。`resolveOverlap` は向きを入れ替える組（Rect と Circle など）で `Vec2.neg` を掛けるので、組ごとのテストを入口へ書き直す時は、組の順をテストの元の順と同じにする（逆にすると期待値の符号が変わる）。静的地形どうしは入口が `None` を返すので、その組の組ごとのテストがあれば入口では書けない（無ければ問題なし。書き直す前に一覧にする）。
- G6 の群ごとの判定（人の決定 ②「レビューで合うと認められた群だけ」に答える）:

| 群 | 判定 | 理由 |
|---|---|---|
| G6a Query | 可 | `with*` の決まりと食い違う名前を直す。`tagOf`→`toIdSet` は List から Set を作り直すので `to*` に合う |
| G6b Curve | 可 | Unity の `PingPong`・`Repeat` と同じ語 |
| G6c Fx | 一部可 | `makeBurst`・`removeExpired`・`itemsOfAll`（`particlesOfAll` と並ぶ）は可。`touches`→`overlapsParticle` は Bool なのに `is*`/`has*`/`can*` でない。`isTouching` などにするか、`touches` は据え置く。agents-pack の 5 か所（perf2d.md 2・engine.json 3。engine.json は expect の正規表現も）を同じコミットで |
| G6d ShaderEval | 可 | 非 pub の `evalMaterial3MipWith`（ShaderEval の中で 2 回呼ぶ）も `3d` にそろえる。残すと綴りが混ざる |
| G6e ViewProjection | `key` だけ可 | `quarterOf`・`firstPersonOf`・`inverseOf` は G0 の `xOf` に合う（上の 2）。`inverseOf` は別の型（`Inverse`）を作るので `as*`（見方を変えるだけ）にも当たらない。`key(m: Mode): String` は `modeKey` より `toKey`（型を変える）が表に合う |
| G6f Journey ほか | 可 | 略語と `at` だけの名前を直す |
| G6g get* | 可 | 決まりの `get*` と食い違う物を直す |
| G6h ハッシュ | 範囲を直せば可 | StateHash には `mixFloat64`・`mixInt64` のほかに `mixBool`（engine_world 2）・`mixInt32`（engine_world 4・test 5）がある。2 本だけ `combine*` にすると同じ Mod で綴りが分かれる。4 本ともにし、docs/physics.md の 28 行目（`StateHash.start`・`mixFloat64`・… の表）も直す（計画は「文書 0」） |

- 改名の置換は sed の `Mod.名前` だけでは同じ Mod の中の素の名前の呼び（`Journey.legDur` を Journey の中で 2 回など）を落とす。直す場所は `bin/fge refactor usages <Mod.名前>` の出力（または refs.tsv の行と列）から取る、と段に書く。engine の .flix に grep で探さない決まりとも合う。

### 5. layers の凍結と slotPath の test

- L4 は `ix.RefCount[d.Sym] > 0` で外す（go/internal/layers/check.go 134 行目付近）。テストの参照も数えるので、計画の読みは合っている。
- **人の決定 ③（read・write は消さず publicApi 側）で G2 の前提が変わった**:
  - `SaveManager.write`・`read` が残るので、`slotPath` の呼び手も `Persistence.save`・`load` の呼び手も残る。**slotPath の test は要らなくなり、Persistence の Mod も消せない**。
  - G2 に残るのは「`SaveManager.read`・`write` を凍結から publicApi へ移す」だけ。凍結は 299 → 297 のまま、publicApi は 11 → 13（計画 5 章の「publicApi は変えない」を直す）。
  - これで G2 の消える pub 4 本・約 30 行は無くなる。0 章の数（19 本・正味 −17・約 −85 行）を引き直す。
- 299 → 297 の効き目そのものは小さい（凍結の一覧から 2 行減るだけ）。数を目標にせず、`bin/fge layers freeze` の差分が想定した 2 行だけかを見る、と書く（並べて動く他の担当の変更が一緒に縮むことがある）。
- slotPath の test の問いへの答え（第 2 弾で read・write を消す時のため）: 参照を残すだけの test なら良くない。ただし「スロット 1 の置き場が `saves/slot1.json`」は既にあるセーブを読めるかの互換の約束（docs/save-compat.md）なので、その What で書けば正しい test になる。publicApi へ足すより、振る舞いを守る分だけ良い。

### 6. 段とテスト

- 1 人で java を回す形・package ごとの段は良い。
- S2 は G1・G2・G3 を終えてから 1 回流す形だが、コミットは組ごとに分けると、赤の時にどの組かが分かる。
- G1 の test の書き直しは「同じ結果になるはず」と確かめていない。`playheadOf` の WhyNot は、手で書いた列に早押しの時刻が入っていても数えないことを言っている。`resumeOn` で組むと早押しは記録自体されないので、その場合を確かめていた test は意味が変わる。書き直す前に、期待値を変えずに通るかを 1 本ずつ見る、期待値を変える必要が出たら止める、と書く。
- G4 の段（S3）の順に、`make sync-engine-full`（前を撮る前と後を撮る前の 2 回）を入れる。

### 7. 人への問い

- notes の末尾で、3 問とも人が「おすすめで」と答えている。ただ計画 7 章には推しの答えが書いていないので、「おすすめ」が何を指すかは notes の書き手の読みに頼っている。問いには推しを 1 行ずつ書く（次の計画でも）。
- 問い 1 は docs/clock.md と lint（`clock-old-sounds`）で既に向きが決まっていて、第 1 弾には効かない。人に聞くより「docs/clock.md のとおり」と書き、第 2 弾の計画で確かめれば足りた。
- 足りない問い: G4 で型（`RasterExtras`）と `noExtras` を足すのはエンジン拡張の相談に当たるか（AGENTS の「実施前に必ず相談」）。推しは「まとめるだけで、できることは増えないので相談 1 行で通す」。

## 必ず直す点

1. **人の決定 ③ に合わせて G2 を書き直す**: read・write・Persistence を残し、2 本を publicApi へ移すだけにする。slotPath の test を外す。0 章・5 章（publicApi 11→13）・見積もりの数を引き直す。
2. **G6e の `quarterOf`・`firstPersonOf`・`inverseOf` を外す**（G0 の `xOf` に合う）。`key` は `toKey` にする。
3. **G6h は StateHash の `mixBool`・`mixInt32` も含めて 4 本にし、docs/physics.md 28 行目を直す**。できないなら G6h を外す。
4. **G6c の `touches` の新しい名前を Bool の決まり（`is*`/`has*`/`can*`）に合わせるか据え置く**。
5. **G4 の画素の比べ方**: 前後とも `make sync-engine-full` を先に流して fpkg の版を記録する。GIF・VideoOut・字の縁の表を通る絵（sound-novel-starter の render-all と GIF 1 本）を比べる物に足す。
6. **G5 の入口の引数の順を `(posA, shapeA, posB, shapeB)` に直し**、向きを入れ替える組で期待値の符号を保つ注意を書く。
7. **改名を手書きの移行メモへ**: 自動の `docs/migrations/<版>.auto.md` は「消えた・増えた」しか出さない。旧 → 新の表を `docs/migrations/<次の版>.md` の手書き側に書く段を S7 に足す（15 本以外の利用者と未 push の枝はこれでしか追えない）。
8. **G4 の型を足す件を問いに足す**（エンジン拡張の相談）。

## 直すと良い点

- `render`（PNG）にも `fontAntialias` を通す（`RenderCache.writePlainPngAntialias` がある）。捨てる欄を `warnLog`・`cache` だけにする。
- G6d で非 pub の `evalMaterial3MipWith` もそろえる。
- 改名の直す場所は `refactor usages` から取ると段に書く（sed の `Mod.名前` は同じ Mod の中の素の名前を落とす）。
- 外の写しは、15 本の選び方（`fge-repos.txt` の出どころ）と「既定の枝だけ」を 1 章に書く。コミット前の取り直しは `git fetch` で全部の枝の先頭を見る。
- G0 の `xOf` の行に `get*` との境（`get*` = 欄・Map を引くだけ／`xOf` = 引数から導く純関数）を書く。
- S2 も組ごとにコミットする。
- G1 の test の書き直しは期待値を変えないことを条件にし、変わるなら止める。
- `bin/fge layers freeze` の差分が想定の行だけかを見る。
