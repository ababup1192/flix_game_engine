# pub-tidy-3 第 2 レビュー（v2 の再レビュー）

読むだけ（java / go / make / flix は回していない）。見た物: pub-tidy-3.md v2・review1・0.128.0.md・`git show v0.127.0:engine_world/src/Grid.flix`・go/internal/layers/check.go・bin/lint-rules/layers.json・`refactor show --cached`（12 本）・../plugin-samples の文字の一致。

## 点数: 88 / 100（前回 68）

## review1 の 7 つ
1. 0.128.0 の読み違い: 直った。3 章・M1・問い 3 とも根拠が ext の数になった。
2. H8 の型: 直った。4 章の後の形は `withStaticLayer` の本文と同じ。問い 2 に移したのも良い。
3. H3: 直った。`valueAt` は表の `xAt`（添字）と `Journey.sampleAt` の前例に合う。
4. H5: 直った。`atTopLeft` は今の `Render.atCenter` と対になり、表の `xAt` の行は変えない。
5. 問い 1 の D: 直った。B が選べない理由（SHOTS_CHECK・WEB_LOAD_GAMES）も書いてある。
6. plugin-samples の時期: 直った（7 章の 1 か所）。
7. H6 と第 2 弾の食い違い: 直った。

確かめた事実: `RenderUtil.sinF`・`sqrtF` と `Num.sin`・`sqrt` は型も本文も同じ（Float64）。`PortableMath.pi` は `Num.pi()` を返すだけ。3a で改名・削除する名前は layers.json の凍結に 1 つも載っていない（`ShaderJson.loadOr`・`HeadlessRender.renderGif` は載っている＝3b だけ）。ext の合計（54・約 200）は表と合う。

## 直さないと実装に入れない所
1. **H9 の移行メモの書き方が事実と違う**。`Grid.inRectOf` は v0.127.0 にすでにある（`inRect` と並んで 95 行目）。だから「同じ版の中で 2 回改名する」「案内の矛盾」は無い。plugin-samples（0.127.0 固定）が `inRectOf` を 5 行呼べるのもこのため。
   直し方: 第 1 弾の行は移り先を `isInRect` に変え（`inRect` → `isInRect`）、第 3 弾の節に `inRectOf` → `isInRect` の行を**必ず**足す（0.127.0 で `inRectOf` を使った人がいる）。「実装の日に選ぶ」をやめて、この 2 行で決めてしまう。
2. **H2 の着手条件が 0 章・6 章と 11 章で食い違う**。0 章は芯を「すぐ（問い 1 に関わらない）」、S1 は H2 を必ず流すが、問い 4 で B（残す）を選べる。S1 を「H1（すぐ）」と「H2（問い 4 が A の時だけ）」に分けるか、0 章に「H2 は問い 4 待ち」と書く。

## あると良い所
- M1 の凍結の根拠は `isPublicAPI`（publicApi の除外表）ではなく、check.go 488 行の `ratchetSet(st.Unused, m.Frozen.UnusedPub)`（名前の集合を比べるだけ）。結論（引数を変えても止まらない）は同じなので、3b の別計画で書き直せばよい。
- H4 の文書のファイル名はまだ「実装の段の最初に引く」のまま（v2 冒頭は直したと書いている）。docs 1 行のファイル名だけでも書く。docs/api-digest/*.md は S4 の `make api-digest` で作り直る物なので、手で直す数に入れない旨を 1 行。
- 0 章の 3b の ext「約 40」は M1 24＋M2 3＋M3 10＋M4 10＝約 47。問い 3 A の「約 27」とどちらの範囲か書き分ける。
- H7 `withBillboardCastShadows` は `withInstanceCastShadows` と対で良い。0 章の「3a-テンプレ」に game-starter 2D の `Color.hex` 1 行が混ざる点は、D でも game-starter だけ先に直す意味は無いので今のままで良い。

## 問いの立て方
5 つとも推しが先頭・選択肢が排他で良い。問い 3 が engine 拡張の相談だと明示されているのも良い。問い 4 は上の必ず直す 2 と一緒に「芯の中の条件付き」と書けば足りる。
