# video-m5-post レビュー 1

点数: **70 / 100**（見立ては正しい。ただ pub の `writeTape` の扱いと、鍵が `-` になる影響と、確かめ方の比べ方に漏れがある）

## 問いへの答え

1. **見立ては正しい**。`VideoOut.tapeCode`（VideoOut.flix:903-909）は `spec#scene == None` の時に
   `App.buildFrame(...)#items ++ staticPausedItems` だけを使い、`#plan` を捨てる。`App.Internal.Paint.applyStack` の items は
   `built#present :: layers#hud` で、present は `ps_` のターゲットを読む。そのため Pass を描かないと、GPU では無いターゲットを読み、SoftRaster では `passImages` が空になって絵が欠ける。
   ShotOut.shoot（:91-101）は同じ `buildFrame` の `#plan` を `Render.passSpecsOf` へ渡していて、static 層も同じく後がけの外に重ねている。動画はこれと同じ形になる。
2. **FrameOf は全部の道に通る。ただし計画に無い所が 2 つある**（下の 1・2）。`video#scene` を読んでいる所は 4 つ:
   `softFrame`・`bakeAll`・`paintWebGpuFrame`・`paintOne`。`planOf` を呼んでいる所は `keyWithoutPainting`・`writeSoft`・`paintWebGpuFrame`・`paintOne`。
   全部を FrameOf から取るなら、`softFrame` は items を引数で受ける形にする（scene を自分で呼ばない）。`planOf` は消す。
   **もっと小さい案**: PassesOf をそのまま残し、tapeCode で `scene = buildFrame#items`、`passes = buildFrame#plan` の 2 つを渡す（1 コマで buildFrame を 2〜3 回呼ぶ）。
   差分は tapeCode とテープの道へ passes を通すことだけで済む。FrameOf は、測って buildFrame の費用が見える時にだけ入れる 2 段目にしてよい。
3. **骨組みを持ち回さなくても絵は正しい**。`PostStack.buildReusing` の doc に「答えは build(...) と同じ」とあり、
   `Internal.Passes.buildReusing` も prev が無い時に `resolveQuality → fieldsOf → assemble` を組み直すだけ。費用は毎コマ Spec を組み直す分で、
   塗る費用（GPU で数 ms、SoftRaster で数秒）より小さい。SoftRaster は 4 本の糸で並べ、鍵は別の糸で作るので、持ち回すと順に依存してしまう。持ち回さないのが正しい。
   計画に「骨組みは持ち回さない（並べる糸の順に依存させない）。答えは同じ」と WhyNot を 1 行書いておく。
4. **history で絵がずれる所は無い**。PostStack は history を読まない（`RenderTarget.historyName` の使い手は TargetTable・HeadlessRender・PassChain とテストだけ）。
   ブルームの縮小の列も同じコマの中の Pass だけを読む。known を持ち回すのも実機の passTargets と同じ役なので問題ない。
   残る差は 2 つ。① `RenderTarget.texelSizeOf` は design × pixelScale（GlOffscreen の scale=2）で決まり、実機の窓の倍率とは違う。
   そのため、テクセルで決まるブルームの広がりは実機と少し違いうる。② sizeClass は design から作る ctx の物で、resolveQuality の段は実機の窓の大きさと違いうる。
   どちらも静止画と同じ差なので、「静止画とそろう」が目標なら許せる。計画の「実機と同じ絵」という言い方は「静止画（make render）と同じ絵」に直す。
5. **A の推奨（塗る）は妥当。ただし理由が足りない**。SoftRaster の道は `--cpu` の時だけでなく、GPU が使えない時の自動の切り替え（`writeGlOrSoft`）・
   `FGE_VIDEO_PAINT=frames:` で一部だけ塗る時・`wanted` が全部でない時にも通る。「CPU だけ外す」案だと、切り替わった時に色が黙って変わる。
   なので、外す案は退ける方がよい。測って遅ければ、外すのではなく、始める時にかかる時間の見込みを 1 行出す案にする。

## 直すべき点（重い順）

1. **pub の `writeTape` が Pass を受けられない（仕様の漏れ）**。`writeTape(settings, video, app, table, flowPath)` は `writeTapeFiles` を通って `writeFrames` を呼ぶ。
   `video` には scene しか無いので、計画を渡す道が無い。「pub の関数の形を変えない」と「writeTape で Pass つき」を両方満たすには、
   非 pub の `writeTapeWith(…, frameOf か passes)` を足し、pub の `writeTape` はそれへ委ねる形にする必要がある（呼び手は今は tapeCode だけ）。`clipCode` も同じで、`writeFrames` から Pass つきの書き出しへ替える。計画に書く。
2. **`Video#scene` が二重の正になる**。FrameOf にしても pub の `Video#scene` は残る。tapeCode の None の道で何を入れるかを決め、
   中の 4 か所（上の 2）が全部 FrameOf から取ることを、`bin/fge refactor usages --label scene --receiver Video` で 0 か所になるまで確かめる手を計画に入れる。
   1 か所でも `video#scene` が残ると、黙って後がけが抜ける（特に `bakeAll`）。
3. **3D の鍵が全部 `-` になる影響が書かれていない**。`keyWithoutPainting` は Pass のあるコマを `-` にするので、後がけのある 3D は GPU の道でも鍵だけの道でも、全部のコマが `-` になる。
   その結果、① WebGPU の道で同じ鍵のコマを写す・render-cache で使い回す仕組みが効かなくなる。② go/internal/migrate（keys.go の noKey・shootplan.go:288）で、変わらないコマの塗りを飛ばす仕組みが 3D では効かなくなる。
   これを「5 触らない物」か「3 決める点」に書き、migrate の時間が延びることを許すかを決める。
4. **確かめ方の画素の比べ方が雑**。① clip の mp4（yuv420）では色の差が圧縮の差に埋もれる。比べるなら `make tape`（encoders が空なら ffv1 で失われない）か、
   `FGE_PNG_PAINTER`／`--cpu` の連番 PNG のコマを使う。② GPU の AgX と SoftRaster の AgX は塗り手が違うので、同じ世界でも画素は一致しない。
   比べは 2 つに分ける。`--cpu` の動画のコマ ↔ 静止画は差がほぼ 0 になるはず。GPU のコマ ↔ 静止画は色調の差（平均の明るさ・彩度）で見る。
   ③ title 区間のコマと SHOT=title の world は時刻が同じとは限らない。同じ world になるコマの選び方を書く。
5. **一部だけ塗る道が重くなる**。`FGE_VIDEO_PAINT=frames:…`・`wanted` が部分の時は、GPU があっても SoftRaster に落ちる（`writeFramesWith` の chosen）。
   後がけ込みだと 1 コマ数秒かかるので、A の測りにこの道も入れる。
6. **2D でも withPassPlan のあるゲームは挙動が変わる**。Pass の無いゲームは計画が空なので、今と同じ鍵・同じ絵になる（ここは良い）。
   一方、`withPassPlan` だけを使うゲームは今まで Pass を描かずに貼っていて、これからは Pass が描かれ、鍵も `-` になる。
   確かめ方の「雛形 2D の動画が前と同じ」に、雛形 2D が Pass を持つかどうかを先に書いておく。
7. **骨組みを持ち回さない WhyNot を書く**（上の 3）。`TapeSpec#scene` の doc は「None なら静止画（make render）と同じ絵」にする（上の 4）。

## 85 点以上にするには

- 2 の 1 に `writeTapeWith`（非 pub）と、clipCode の切り替えを書く。
- まず小さい案（PassesOf のまま、buildFrame を 2 回呼ぶ）で入れて測り、FrameOf は測った後の 2 段目にする。
  FrameOf を先にやるなら、`video#scene` を読む 4 か所を名前で挙げ、usages で 0 になったことを確かめる手順を書く。
- 鍵が `-` になる影響（WebGPU の使い回し・migrate）を決める点に足す。
- A は「外す」案を消し、自動の切り替え・一部だけ塗る道も同じ絵になる、を理由に足す。
- 確かめ方は「ffv1／PNG のコマで比べる」「`--cpu` は静止画と差ほぼ 0、GPU は色調で見る」「同じ world のコマを選ぶ」に直す。
