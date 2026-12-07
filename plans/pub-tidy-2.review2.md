# pub-tidy-2 第 2 レビュー（第 2 弾・第 2 版）

読むだけ（コードは直していない・java / make / go は回していない）。見た物: pub-tidy-2.md 第 2 版・review1・0.128.0.md・layers.json・refs.tsv（10:47 の索引）。plugin-samples は crate-push・tiny-tactics の .flix を python の文字の一致で、templates・ext-repos も同じく数え直した。

## 点数: 84 / 100（第 1 版 74）

| 物差し | 点 | 一言 |
|---|---|---|
| 数えの正しさ | 19 / 20 | 抜き取りは合う。`Grid.inRectOf` plug 5（コメント込み）・`GameEngine.getKey`/`getKeys` は外 0・tpl 0・plug 0・`GpuShot.shotOf` は templates・ext・plug とも呼び 0（`GpuShot.*` の呼びは `renderShots`・`modeOf`・`connect`・`Mode.Off` だけ） |
| 名前と動詞の表 | 15 / 20 | `writePairs`・`isTouching`・`build*`・`compute*` は良い。`getKey`→`keyOf` は表には合うが、同じ中身の `InputMap.keyOf` と名前が重なる（下の 2） |
| 第 2 弾と第 3 弾の分け方 | 17 / 20 | `inRectOf` は第 3 弾へ移った。`GpuShot.shotOf` の改名は「外を壊さない」の線上にある（下の 1） |
| 門と文書 | 16 / 20 | G2-1 の案内の直し・lint の hint・凍結 297→292 は直った。0.128.0 の書き直しの文に計画の組の名前が入る・G2-0 に古い根拠が残る（下の 3・4） |
| 人への問い | 9 / 10 | 残り 1 問（`InputMap.keyOf` の一本化）は外を壊す物なので問いにするのは正しい |
| 見積もり・順番 | 8 / 10 | 9.8 h は組の増えに合う。S4 に `getKey` を置いた順も良い |

## review1 の 6 点の確かめ

| # | 中身 | 判定 |
|---|---|---|
| 1 | `Grid.inRectOf` を外す | 直った（3 章へ・0.128.0 の 57 行は触らない） |
| 2 | `GpuShot.shotOf` を消さない | 直った（消さない）。ただし改名の扱いが新しい論点（必ず直す 1） |
| 3 | 0.128.0 の 19 行 | 直す段（S5）は入った。文の書き方に 1 点（必ず直す 3） |
| 4 | G2-1 の文書・時計を使わないゲーム | 直った。time-audio.md・modules/time.md・agent-eval.md・`progressOn` の doc・移行メモの 2 通りの表・forbid.json の `whenProject` を外す件まで入った。`Clock.startAt`・`Clock.zero`・`Timeline.Playback` は pub で在ることを索引で確かめた |
| 5 | 凍結 297→292 | 直った（5 行の名前も合う） |
| 6 | `getKey` を `get*` の例外に書かない | 直った（G2-0 の 45 行）。改名先の名前は必ず直す 2 |

層の向きは計画者の言うとおり。refs.tsv で `getKey`・`getKeys` の呼び手は `DocField.Internal`（src/engine_world/DocField/Internal.flix 141・153）と `InputMap`（src/engine_world/InputMap.flix 36・42）で、どちらも engine_world から engine を呼ぶ許される向き。第 1 弾 6 章の「engine の DocField が呼ぶ」は書き間違い。

## 必ず直す

1. **`GpuShot.shotOf` は改名せず、G2-0 の例外（`VideoOut.settingsOf` と同じ枠）に入れる**。
   - 見えている呼びは 0 なので、数えのうえでは第 2 弾の線（外の呼び 0）を満たす。ただしこの口は agents-pack/guide/check.md がゲームを作る人に案内している口で、案内どおりに書いた見えないゲームは改名でコンパイルが通らなくなる。ほかの第 2 弾の名前（test と engine の中だけ）とは利用者の見込みが違う。
   - `src/render_gl/GlOffscreen.flix` 249 行（engine_full の写しも）の doc が「入口の頭で設定を読む所（`VideoOut.settingsOf`・`GpuShot.shotOf`）」と 2 つを並べて書く。片方（`settingsOf`）は古い口として例外で据え置き、もう片方だけ改名すると流儀が割れる。改名するならこの doc も直す物の一覧に要るが、計画の一覧に無い。
   - 第 3 弾へ回すほどの効き（pub は減らない・名前だけ）も無い。**据え置き＋G2-0 の例外の行に `GpuShot.shotOf` を足す**のが筋。G2-2 は 10 名・改名は 17 名・S3 の engine_full の段は VideoOut の 2 名だけになる。
2. **`getKey`→`keyOf` は同じ中身の 2 本を同じ名前で残す**。`InputMap.keyOf(name)` の本文は `GameEngine.getKey(name)` を呼ぶだけ、`keysOf` も同じ。改名すると `GameEngine.keyOf` と `InputMap.keyOf` が同じ引数・同じ型・同じ doc で並び、AI はどちらを使ってもよいことになる（pub は減らない）。
   層の向きを確かめた結果、別の手がある: 呼び手 2 つ（`DocField.Internal`・`InputMap`）は両方 engine_world にいるので、**本文（`GameEngine.allKeys()` を探すだけ・`allKeys` は pub）を `InputMap.keyOf`・`keysOf` へ移し、`GameEngine.getKey`・`getKeys` を消し、`DocField.Internal` は `InputMap.keyOf`・`keysOf` を呼ぶ**。外 0・tpl 0・plug 0 なので外を壊さず、pub −2 で名前の重なりも残らない。TestKey の 2 本は engine_world の test（InputMap の test）へ移す。
   - 人の決定待ちなので点への影響だけ書く: **入れる（`keyOf`・`keysOf` の改名）なら −2 点**（重なりを作る）。**外す・または上の「InputMap へ寄せて消す」なら ±0**（寄せる方は 8 章の問いも要らなくなる）。
3. **0.128.0 の 19 行の書き直しの文に計画の組の名前（`G2-4`）を入れない**。移行メモはゲームを作る人が読む物で、`G2-4` は通じない。
   書き方の推し: 19 行は「テンプレートの開発用の配線」の節の文なので、その節の意味（描き出し・動画・flow の入口は今のまま動く）はそのまま残し、**「描き出しの入口（`renderPng*`・`renderGif`・`renderImage*`・`silhouettePng`）は変えていない。補助の口の非 pub 化と `passImagesOf` の改名は下の『pub の整理 第 2 弾』の節」**とする。`renderGif` は `renderGifFull`・`renderGifFonts` が非 pub になるので、`renderGif*` と書かないことに気をつける（計画の文は `renderGif` で正しい）。
4. **G2-0 と 3 章に古い根拠が残っている**。G2-0 の 44 行と 3 章の `Flow.Cli.*` の行が「0.128.0 の移行メモが 1 文字も変えないと約束している」と書く。19 行は「その版で変えていない」という説明で、先の版の約束ではない（しかも S5 で同じ文を狭める）。この根拠を docs/engine-dev.md に書くと、狭めた後の移行メモと食い違う。
   根拠を「外の呼びが多い古い口（tpl 5/5/10・ext 12/12/31）」へ書き換える（据え置く結論は同じ）。

## 直すと良い

- 0 章の「外のゲームの呼び手 全部 0」の例外の行に、`GpuShot.shotOf` を据え置きにした場合はそれを消す。改名のまま残すなら「案内している口で、見えない利用者がいる見込み」と書き、移行メモの表に入れる。
- 1 章の `plug` 列の説明が「crate-push の src・lint」「`plugins/`（今は無い）」のまま。tiny-tactics を足し、数える範囲を src・test・lint・web と書く（c2.py は debug・atelier まで潜って遅い）。1 章の「索引は 08:59」も 10:47 に直す。
- 6 章 3 の「親が先に引いたファイル」に `Grid.flix` が残っている（第 3 弾へ移した）。`GameEngine.flix`・`InputMap.flix`・`DocField/Internal.flix` を足す。
- forbid.json の `whenProject` を外すと、lint の id `clock-old-sounds` の説明（docs/clock.md・0.46.0.md の表は履歴なので残す）が「時計のあるプロジェクトだけ」と読める所が残る。docs/clock.md の 65 行を同じコミットで直す。
- `Lifetime.fire` の WhyNot は「Fx の Burst が秒で持つため」で良い。`elapsedOf` にも同じ 1 行か、`fire` を指す 1 行を足す。
