# pub-tidy-3 第 1 レビュー（第 3 弾）

読むだけ（コードは直していない・java / make / go は回していない）。見た物は pub-tidy-2.review1.md と同じ。数えは c2.py（10:47 の索引）と、plugin-samples の src・test・lint・web への python の文字の一致。

## 点数: 68 / 100

| 物差し | 点 | 一言 |
|---|---|---|
| 数えの正しさ | 15 / 20 | 抜き取った 17 名の外Mod・test・tpl・bench・ext は計画と合う（`Hash01.at` ext 74・`Color.hex` 41・`sinF` 24・`Render.at` 29 など）。plug 列は `tiny-tactics` が増えて古い（`Color.hex` 1→2・`withStaticLayer` 4→6・`ShaderJson.loadOr` 1→2） |
| 名前と動詞の表 | 11 / 20 | H1・H2・H7 は良い。H3 の理由が表の `xAt` の行と食い違う。H5 の「`At` = 中心」を表に書く案は表の `Journey.sampleAt`（時刻）と食い違う。H8 の前→後の書き方が実際の型と違う |
| 3a と 3b の分け方 | 15 / 20 | 3b の 4 組に「engine 拡張・要相談」の印があり、問い 4 が通るまで着手しないと書いてある。M1 の「絵に触る」・M4 の T1 待ちも書いてある（T1 は入ったので待ちは解けた） |
| 門と文書・画素 | 14 / 20 | M1 の画素の確かめは第 1 弾の G4 と同じ撮り方で良い。3a の各組の文書の洗い出しが「実装の日に確かめる」で止まっている所がある |
| 人への問い | 7 / 10 | 問い 1 の選択肢に「他のテンプレに当たる組を外す」が無い。問い 3 の A が第 2 弾に無い組を前提にしている |
| 見積もり・順番 | 6 / 10 | 3a の 8.5 h は組の数に合う。plugin-samples を直す時期が 2 か所で食い違う |

## 計画の後で変わった事実の反映

- T1 は main に入った（86133cac3）。M4 の「T1 の取り込みの後」の待ちは解けた。0 章と 4 章の M4 の注記を直す。
- plugin-samples に `tiny-tactics` が増えた（engine 0.127.0 に固定）。`Grid.inRectOf` が第 2 弾から移ってくるなら（第 2 弾レビューの必ず直す 1）、第 3 弾の表に足す（plug 4・ext 0・tpl 0）。

## 必ず直す

1. **「0.128.0 の移行メモが 1 文字も変えないと約束した」の読み違いを直す**。0.128.0.md の 19 行は「（この版では）`HeadlessRender.*` を 1 文字も変えていない」という**その版の変更の説明**で、先の版を縛る約束ではない。しかもその版はまだ出していない（最新の tag は v0.127.0）。
   この読みを根拠にしている所（3 章の `Flow.Cli.*`・`VideoOut.settingsOf` の据え置き・M1 の「約束を取り消す」・問い 4 の C）を、**外の呼びの多さ（ext 12/12/31）**を根拠に書き直す。据え置く結論は変わらないが、根拠が違うと次の見直しで同じ議論をやり直す。
2. **H8 の前→後の書き方が実際の型と違う**。`withStaticLayers` は `f: w -> List[StaticLayerSpec]` を取り、`withStaticLayer` の本文は `withStaticLayers(world -> { id = "", key = key(world), items = () -> build(world) } :: Nil, app)`。計画の `App.withStaticLayers(List#{ (key, build) })` では型が通らない。
   正しい置き換え例を書く。そのうえで、置き換え後の形は 1 層のゲーム（game-starter 2D が 4 行）にとって明らかに長くなり、減るのは pub 1 本だけ。**H8 は外すか、問いにする**のが推し（Unity・Godot とも「1 つだけ」の便利な口を残す流儀は普通）。
3. **H3 の理由を直すか、H3 を外す**。表の `xAt` の行は「時刻・位置・**添字** 1 つの点での値」で、`Hash01.at(index, channel)` は添字での値なのでこの行に合う。「`at` は添字の語と取り違える」は理由にならない。
   直すなら第 1 弾の前例（`Journey.at`→`sampleAt`：素の `at` を `xAt` へ）に合わせて `Hash01.valueAt` か `sampleAt` にする（`hash` は値域 [0, 1) の小数を返すことを言わず、Mod 名の繰り返しになる）。ext 74 行・tpl 16（retro3d 15）を壊す価値があるかは、問い 1 と一緒に人へ出す。
4. **H5 の「`At` = 中心と動詞の表に 1 行」をやめる**。表の `xAt` は `Journey.sampleAt`（時刻）・`Grid.cellAt` なども含み、「中心」は RawDraw の図形だけの約束。書くなら RawDraw の doc か docs/modules に「RawDraw の `*At` は中心で置く」と書く。
   名前は、すでにある `Render.atCenter` と対にして `Render.at`→`atTopLeft`（`atCenter` は据え置き）にすると、改名が 1 本で済み、何を基準に置くかが名前に出る。`placed`・`placedCentered` は「どこを基準に置くか」が名前から消える。
5. **問い 1 の選択肢に D を足す**。人の決まり（記憶の「触るテンプレは game-starter 2D・3D だけ」・hd2d は別リポジトリへ移す予定）に当たるので、問うのは正しい。ただし B（他の 5 本は赤のまま）は Makefile の `SHOTS_CHECK`（rpg・sound-novel・tidepool）と `WEB_LOAD_GAMES`（retro3d）が赤になるので実際には選べない。
   **D. 他のテンプレに呼びがある組（H3・H4・H5・H6・H7）を第 3 弾から外し、テンプレに当たらない H1・H2（と、問いの答えしだいで H8）だけ進める**を足す。推しは D（3a は約 2〜3 h に縮むが、決まりを破らず、外の ext も約 55 行で済む）。人が「機械置換だけなら他のテンプレも触ってよい」と言った時だけ A。
6. **plugin-samples を直す時期をそろえる**。0 章は「第 3 弾の前に plugin-samples の側を直す」、5 章 S6 は「仕上げで直す」。plugin-samples は engine 0.127.0 に固定した別のリポジトリなので、engine の第 3 弾の前に直すと 0.127.0 で型が通らなくなる。
   「engine の版を上げる時に plugin-samples 側で直す（置換表のとおり）」と書き、直す名前に `Color.hex` 2・`App.withStaticLayer` 6・`ShaderJson.loadOr` 2（M2）・`Grid.inRectOf` 4（第 2 弾から移るなら）を挙げる。
7. **H6 と問い 3 の A の食い違い**。A は「`rotatedAroundAll` の重複だけ第 2 弾に回して消す」と書くが、第 2 弾の計画にその組が無い。A を推すなら第 2 弾に G2-7 を足す（`rotatedAroundAll` は外 0・test 3。`turnedAll` は tpl 1 なので残す側）か、A の文から「第 2 弾に回す」を消す。

## 直すと良い

- H2 `PortableMath.pi` は `Num.pi()` を返すだけの写しなので消すのは筋が通るが、`PortableMath.sin(PortableMath.pi())` と同じ Mod で書ける便利さを失う。ext 13 行を壊す価値は小さい。D を採るなら H1 と一緒に問いへ載せてもよい。
- H4 `Color.fromHex` は `toHex` と対で、Godot の `Color.from_string`・多くの色の道具の `fromHex` と同じ語で良い。表に `from*` の行が無いので、G2-0 で「`fromX` = X から作る（`toX` の逆）」を 1 行足すと次の改名で迷わない。
- M2 は `ShaderJson.loadOr`（凍結）の引数を増やすので plugin-samples の 2 行も手で直す。数え直しの表に入れる。
- M1 の「凍結 4 本は名前が同じなら引数の形を変えても layers に止められない」は、`layers check` が名前だけを見ることを go/internal/layers で確かめてから書く（第 1 弾の review2 が `isPublicAPI` を確かめたのと同じ）。
- 3a の各組の文書の洗い出しは「実装の日に cnt.py -v で」になっている組がある（H4）。docs の行数は c2.py で出ているので、計画の段でファイル名まで引いておく。
- 0 章の ext 約 230 行は、問い 1 の答え（D なら約 55 行）ごとに書き分ける。

## 問いへの意見

1. **他のテンプレの呼び**: 上の必ず直す 5。D を推す。A は人が決まりを緩めた時だけ。
2. **Render の飾り**: A（見送り）に賛成。`outlineA` が凍結で半端になり、ext 約 520 行は 1 つの改名で配る量を超える。
3. **H6（`turned` 系）**: A（入れない）に賛成。単位の型 `Turns` を足すのは engine 拡張で、名前が決まらない組を版に混ぜない。`rotatedAroundAll` の扱いは必ず直す 7。
4. **3b**: 人が決める物（engine 拡張）で、問いにしたのは正しい。A（M1・M2 だけ）に賛成。ただし M1 の根拠は「約束の取り消し」ではなく必ず直す 1 のとおり。M4 は T1 の待ちが解けたが、pub −3 で効きが小さいので見送りのままで良い。
5. **版の配り方**: A（1 つの移行メモにまとめる）に賛成。これは決まり（版ごとに 1 つの移行メモ）で決められるので、問いから外してよい。
