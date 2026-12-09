# video-easy レビュー 2（読むだけ）

点数: **88 / 100**（review1 の 74 点から。必ず直す 1〜9 は計画に入った。残りは新しく入った仕組みの細部と、書き残しの食い違い）

## review1 の必ず直す点の確かめ

| # | 直ったか | 所見 |
|---|---|---|
| 1 `--cpu` と ffmpeg | 直った | §1・M3 (c) とも「`--cpu` でも要る」。|
| 2 flow-mp4 と sound-novel | 直った | flow-mp4 の中で `$${FFMPEG:-}` → `fge ffmpeg --require`。|
| 3 FLOW_CLIP の黙った外れ | 直ったが穴あり | `[video] clip →` の行と mp4 の有無で 2。ただし下の「穴 1」。|
| 4 ゲームの根の devbox | 直った | PATH の次。ただし `Resolve(engineDir, env)` の引数にゲームの根（cwd）が無い。引数に足す。|
| 5 作業フォルダ | 直った | `debug/video/clip/<名前>/`。tape-shoot の `rm -rf debug/video/$(2)` は `clip/` に届かない（`$(2)` に `/` は入らない）。|
| 6 mark 無しの定義 | 本文は直った・M2 は古いまま | §1 は「in_/out_ の組が 0」。M2 の Cut (2) とテストの列は「mark が無い時」のまま。場面名だけの flow（3D の tape.flow）を全体 1 区間にするテストを足す。|
| 7 `@N` を flow check に | 直った | M3 に go/internal/flow/check.go:252。|
| 8 played と heard | 直った | played は間引かない・heard は別欄・範囲外 2 本の `flix check` の段あり。|
| 9 lock は 2D だけ | 本文は直った | notes の段 1 の行（「2D・3D に devbox.lock あり」）は古いまま。|

## 新しく入った仕組みの穴

1. **古い engine の検出が撮り終えた後**（必ず直す）。`[video] clip →` は新しい engine が出す行なので、古い engine では「行が出ない」ことが分かるのは終了後 — 全コマの tape（66 秒の flow で GPU 25 秒〜Soft 4 分）を `debug/video/clip/<名前>/` に書き終えてから。撮る前に分かるようにする: engine の版（flix.toml の version か engine_full の VideoOut に FLOW_CLIP があるか）を Go が java の前に見る。版の線は M2 を入れる版。行の確かめは二重の守りとして残す。終わりに外れた時は作業フォルダを消す。
2. **heard にはつなぎ目の位置が無い**（必ず直す）。`List[(Played, Bool)]` では、等倍の区間どうしのつなぎ目（in_a の終わり → in_b の始まり。どちらも true）が分からず、§1 の「つなぎ目のフェード」を入れる所が無い。区間の番号を持たせる（`(Played, Bool, Int32)` か区間ごとの列 `List[List[…]]`）か、フェードを入れる所を Cut が返す。フェードを書く所（VideoOut の writeAudio の後で画素ならぬ標本に掛ける・AudioMixdown は直さない）も 1 行で決める。
3. `Flow.Cut.clipOf(env): Option[ClipSpec]`: engine_world の Flow に動画の env 名（FLOW_CLIP・FLOW_FPS）と出力パスが入る。純粋でテストできる利は大きいので置いてよいが、ClipSpec は「mp4 のパス・fps」だけに絞り、Encoder の旗は VideoOut に残す（層の中身が動画に寄り過ぎない）。
4. `.part.mp4` の rename は ffmpeg の終了コードを待ってから。GPU の道は startEncoders の Process を誰が wait するかを M2 の表に 1 行（今の道は frames.mkv で mix が後から束ねるので、待つ所を確かめる）。

## 書き残しの食い違い（直すとよい）

- M3 の「汎用性」がまだ「雛形・ベンチ・sound-novel で効く」。§0.5 と M3 (e) のとおり sound-novel は対象外。
- §5 の段取りが「M4 は .flix は E2e.flix だけ」のまま。M4 は E2e.flix を触らない（決定）。M4 は .flix を触らない、に。
- notes の末尾に「レビュー 1 の反映」の節が 2 回ある。
- M2 のテストの列に「`in_a@4` と `out_a` が組になる（`out_a@4` は Err）」を足す。

## M1 だけ先に入れて役に立つか

**役に立つ**。`make tape` は ゲームが engine の mk/tape.mk を include しているので、M1 だけで撮る前に ffmpeg を探して FFMPEG を export → Flix の settingsOf が拾い、GPU の道（66 秒で 25 秒）に乗る。ffmpeg が無ければ java の前に止まり、撮り終えてから mp4 で落ちる 4 分の無駄が消える。compare・tapecheck も同じ探しになる。効かないのは、古い engine を指すゲーム（mk も古い）と、Go を通らない直呼び（headless-run の任意の項目を入れれば消える）。M1 の受け入れに「`make tape` を ffmpeg が PATH に無い所で流し、GPU の道（frames.json の painter = gl）になる」を 1 本足すと、M1 単独の効果が測れる。
