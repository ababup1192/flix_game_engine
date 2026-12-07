# scope-guide 第 1 レビュー（opus・読むだけ）

## 点数: 70 / 100

骨組み（scope は横・origin は縦・絞りは origin=engine にだけ・名指しは通す・沈めて隠さない）は人の決定に沿っていて筋が良い。
ただ、**今の既定（テンプレの topics が `["all"]`）では絞りが 1 件も効かず、測りも前後で差が出ない**。ここが直らないと 2.85 日の成果が見えない。
ほかに scope の「常に開く」の定義が節によって食い違い、9 つのうち 5 つは絞りに効かないラベルになっている。

## 所見

### 1. 9 つの scope の切り方
- 横の区切りという考えは良い。ジャンル名は入っておらず、プラグインとも重ならない（origin で分けるので持ち主が 2 つにならない）。
- **ただし絞りに効くのは 3d・px・web-out・tools の 4 つだけ**。2d・ui・audio-time・input-window・check は §7 で「常に開く」に数えている。今はラベルを付けても何も減らない。手で振り分ける量（engine_world の平らな 134 Mod）だけが増える。
- **「常に開く」の食い違い**: §3.1 は「scope が `core` か topics にある物」を残すと書く。でも §2.1 の 9 つに `core` が無い（§2.2 は Yarn を「core 側の 1 つの scope」に置く）。一方 §7 の 3D の見込み（3,100 本・9% 減）は、2d を常に開く前提で数えている。§3.1 の読み方なら、`topics=["3d"]` のゲームは 2d も ui も範囲外へ落ちる。どの scope が常に開くかを表で決めていない。
- **置き場では決まらない物が engine 側にもある**（下書きの前提より多い）:
  - `engine/src/render2d/` に InputEvent（input-window）・AudioStreamPlayer（audio-time）・Splash・BootFont・Transform・Visual・CanvasLayer（2D 専用ではない）が居る。
  - `engine/src/scene3d/Hit.flix` は 2D の当たりの形（px 単位・digest の説明）で、Shadow（2D の影）が使う。scene3d→3d の path 規則では誤って 3d になる。Vec3・Mat4・Quat も 2D の物から参照されうる。
  - engine_world は平ら。Light（2D の光）・Material（粒）・Shadow・Mirror・Daylight・Terrain・Physics（2D と 3D）・CameraRig・Viewport・Persp・Depth・WallFaces は、頭の語でも決まらない。「例外 10 本前後」は少なすぎる見込み。
- topics（3d・2d-pixel・web・web-publish・tools…）と scope（3d・px・web-out・tools…）で名前が 2 組になる。対応表が要り、AI が覚える語も増える。絞りに効く scope は topics の名前にそろえる方が安い（`px`→`2d-pixel`、`web-out`→`web-publish`）。

### 2. 効き目の見込み
- **既定で 0**: game-starter・game-starter-3d とも `"topics": ["all"]`。§3.5 は all なら絞らない。新しいゲームは何も効かず、§5 の測り（この 2 つで流す）も前後で差が出ない。
- core.ids の 30 題のうち、scope で変わりうるのは 3D・ブラウザ版の題くらい。「迷い」の 10 題（Sprite/PxSprite・Render.at/boxAt・soundsBetween/soundsOnClock・withPostStack・lightAt/glowAt…）は**同じ scope の中の取り違え**なので、scope では減らない。効くとすれば legacy の沈めの方。
- 数の単位が手数と合っていない: 出るのは上位 8 件だけ。効くかどうかは「上位 8 件に範囲外の物がいくつ入っていたか」で決まる。「語を含む行の数」で 3 割と言っても、手数の見込みにはならない。§5.4 の go の測り（20 問・無料）を **S1 の前の go/no-go の門**に上げるべき。
- legacy は Mod 単位（`"Sprite": …`）だけで、`soundsBetween`・`withPostStack` のような**宣言単位の古い口**を書けない。迷いのお題の半分は宣言単位。
- もっと効く手: api の当たりを Mod ごとにまとめる（1 Mod 1 行＋当たった宣言の数）。241 件が数十行に縮み、範囲外の件数より手数に直接効く。scope と並べて S0 の go の測りで比べる価値がある。

### 3. プラグインの足場
- origin 欄・requires の推移・循環の検査は小さく、縛りすぎではない。
- **§2.4 と §10.2 で、今回入れる検査が食い違う**。§2.4 は「origin 不明の Mod を止める」だけ。§10.2 は refs による向きの検査。プラグインが 0 個なら、向きの検査は何も止めない。
- 足りない物:
  - (a) 「プラグインへ出す予定の Mod」の印（`plannedOrigin: talk`）と、その印を持つ Mod への engine からの参照数を凍結する検査（layers の frozen と同じ形）。今は Flow→Yarn の 1 件だけだが、移す日までに増えるのを止められる。データだけで実体は要らない。
  - (b) 宣言に engine の版の欄（`engine: ">=0.13x"`）を置く場所だけ空けておく。
  - (c) scope 名を変えた時にプラグインの `uses` が壊れる。scope 名を topics にそろえるか、別名の表を持つ。
- `uses` が常に開く scope（ui・audio-time・2d）を指しても絞りは変わらない。足場のテストは「uses が開く scope が実際に絞りへ効く」例（例: 3d を uses するプラグイン）で書くこと。

### 4. talk の振り分け
- Flow.vocabJson → Yarn.escape: 索引で確かめた。src からの逆向きはこの 1 件だけで、計画どおり。`Yarn.escape` の中身は JSON の文字列を逃がすだけで、Yarn とは関係ない。直し先は「Json 系か Flow の中」と書き分けるより、**engine/core に移った JsonCodec 側（JSON の文字列を作る口）**と 1 つに決めてよい。移す段の 5 分仕事。
- talk の Mod が engine から使う物: JsonCodec・Clock・Render・UiStore・Curve・TextDraw・DocJson・FontAtlas など。`uses [ui, audio-time, 2d]` と合う。core（JsonCodec 等）が常に開くなら足りる。
- RichText・UiDialog を talk へ入れる案: 索引の上では engine の src に使い手が居ない（RichText は UiDialog・Yarn だけ）ので、筋は通る。ただし:
  - layers.json の ui の役の説明に「RichText」と「メニュー」が載っている。移す時は layers の説明も直す（今回は触らないで良いが、§10.3 に書く）。
  - **templates は索引の外**。game-starter（2D）が UiDialog・RichText・UiTypewriter を使っていれば、talk を入れないと 2D の会話ウィンドウが無くなる。振り分けを決める前に、templates の使い手を数える段を §10.3 の「迷い」に足す。

### 5. 段・テスト・見積もり
- S1 の 0.5 日は、engine_world の頭の語の取りこぼし（24 Mod・264 本）と、上の誤りのある path の例外を考えると足りない。0.75〜1 日。逆に、絞りに効く 4 scope＋core だけにすれば 0.5 日に収まる。
- go のテストに足すべき物:
  - module の当たりの scope（Mod 名の取り出し）。
  - `route`・`bin/fge api` の名指しが絞られないこと。
  - topics が無い・all・engine 根の 3 つ。
  - legacy の宣言単位。
  - 当たり 0 件で範囲外 3 件を出す時の順。
  - origin が path の頭で決まること。
- 合計は 2.85 日のままで良いが、§5.4 の go の測り（0.25 日）を S0 の直後へ動かし、効かなければ S1 以降を止める分岐を書く。

### 6. 人への 3 問
- 問 1（Mod 単位・置き場から）は技術の判断で、人に聞かなくて良い（計画で決めてよい）。
- 問 2 は 4 つを 1 問に束ねている。人が決めるのは RichText（と UiDialog）の行き先だけ。px を engine の scope にするのは人の決めた規則（ジャンル名を使わない）から決まる。test-flow→check は技術の判断。
- **人に聞くべきなのに無い問い**: テンプレ（game-starter 2D・3D）の topics を `["all"]` から具体的な分野（例: 2D は `["2d-pixel"]`、3D は `["3d"]`）へ変えてよいか。または all の時に `Detect`（素材の目印）を使って推定してよいか。これが決まらないと効き目は 0。推し: Detect を既定にし、all は「明示で全部」の意味に限る。
- 問 3（沈めるだけ）は良い問い。推しも妥当。

## 必ず直す点
1. topics が `["all"]` の時の扱いを決め直す（テンプレの既定を変えるか、Detect で推定する）。これを人への問いに入れる。§5 の測りも、絞りが効く設定のゲームで流すと書く。
2. 「常に開く」scope の集合を 1 つの表で決める（`core` を 9 つの一覧に入れるか、常に開く scope を列挙する）。§2.1・§3.1・§7 の 3D の見込みを合わせる。
3. path の規則の誤りを直す: render2d の InputEvent・AudioStreamPlayer、scene3d の Hit・Vec3・Mat4・Quat を例外に書く。engine_world の 2D/3D 混ざり（Light・Shadow・Physics・PostStack…）の例外の見込みを数え直す。
4. §5.4 の go の測り（上位 8 件に範囲外が何件入るか・正解の順位）を S1 の前の go/no-go の門にする。
5. §2.4 と §10.2 で「今回入れる検査」をそろえる。

## 直すと良い点
- 絞りに効かない scope（2d・ui・audio-time・input-window・check）は今回作らず、`core`（常に開く）にまとめる。名前は topics にそろえる（`2d-pixel`・`web-publish`）。手で振り分ける量と語の数が減る。
- legacy を `Mod` と `Mod.名前` の両方で書けるようにする（soundsBetween・withPostStack のような宣言単位の古い口）。
- api の当たりを Mod ごとにまとめて出す案を、go の測りで scope と比べる。
- `plannedOrigin` の印と、engine から talk 候補への参照数の凍結検査を足す（データだけ）。
- Yarn.escape の直し先を JsonCodec 側と 1 つに決める。
- RichText・UiDialog の振り分けの前に、templates（game-starter）の使い手を数える段を足す。
- 人への問いは 3 つ（RichText/UiDialog の行き先・all の扱い・古い口を隠す時期）にする。問 1 と問 2 の残りは計画で決める。
