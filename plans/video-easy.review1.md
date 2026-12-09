# video-easy レビュー 1（読むだけ）

点数: **74 / 100**（調べが厚く、M1→M3 の切り方と「撮る前に止める」は良い。`--cpu` の矛盾・既存の口を壊す所・古い engine での黙った外れが残る）

確かめた所: VideoOut.flix（settingsOf・FlowTake・flowTake・segmentsOf・writeFlow・writeTape・writeAudio・writeGlOrSoft・startEncoders・startOne・tapeCode）、Flow.Parse の mark（`"mark" :: name :: Nil`）、Flow.Played/Outcome、FlowVideo（雛形 2D・3D・sound-novel）、mk/tape.mk（flow-mp4・tape-shoot・tape-args）、sound-novel の Makefile:64、compare.findFFmpeg・tapecheck.findFFmpeg・javacmd・bin/java-resolve.sh、go/internal/flow/check.go:252、雛形の devbox.*。

## 必ず直す点

1. **`--cpu` と ffmpeg の矛盾**。M3 (c) は「`--cpu` の時は ffmpeg 要らない」、§1 は「ffmpeg 無しで撮る明示の口」。だが M2 ④ の Soft の道も連番 PNG→mp4 と audio.f64→AAC に ffmpeg を使う。`--cpu` は「GPU を使わない」だけにし、ffmpeg は常に要る（撮る前に検査）と書き直す。ffmpeg 無しで出せる物（PNG 連番＋audio.f64 のまま）を口にするなら別の旗。
2. **`flow-mp4` を `"$$FFMPEG"` にすると sound-novel が壊れる**。templates/sound-novel-starter/Makefile:64 が `$(call flow-mp4,…)` を FFMPEG を export せずに呼ぶ。探しは flow-mp4 の中に入れる（`ff=$${FFMPEG:-}; [ -n "$$ff" ] || ff=$$("$(ENGINE)/bin/fge" ffmpeg --require) || exit 2`）か、`$${FFMPEG:-ffmpeg}` で既定を残す。
3. **FLOW_CLIP が黙って無視される道**。(a) 古い engine_full（td の local.mk が指す spike-f・0.127.0 の配った engine）の tapeMain は FLOW_CLIP を知らず、全コマの tape を書いて 0 で終わる。(b) sound-novel の FlowVideo.play は独自実装で tapeMain を呼ばない（計画の「sound-novel で効く」は誤り）。→ clipCode は始めに `[video] clip → <mp4>` を 1 行出し、Go はその行と mp4 の有無で確かめ、無ければ「この FlowVideo / engine は video に対応していない（engine を上げる・雛形の FlowVideo を写す）」で 2。M3 の (b) の検査は「pub def play がある」では足りない。
4. **探し順にゲームのフォルダの devbox が無い**。配った engine（go/ 無し）には .devbox が無く、M1 の「engine の devbox」はゲームを作る人の環境で効かない。雛形の devbox.json に ffmpeg を足すなら、cwd（ゲームの根）の `.devbox/nix/profile/default/bin` を PATH の次に入れる（Studio・素のターミナルは devbox shell の外）。
5. **作業フォルダが make tape と同じ `debug/video/<名前>/`**。tape-shoot は `rm -rf debug/video/$(2)` してそこへ書く。video が成功時に消すと tape の途中物を消し合う。`debug/video/clip/<名前>/` など別の置き場に。
6. **「mark 無し」の定義**。雛形 3D の tape.flow は `mark title/plaza/…`（場面名）を持つ。「mark が 0 個」ではなく「in_/out_ の組が 0」を全体 1 区間と定義し、その時 `[video] in_/out_ が無いので全体（N 秒）` を 1 行出す。M4 で tape.flow の場面名を in_walk/out_walk に替えると tape の頁の場面名が `in_walk` になる（調査 A 所見 5）ので、場面名は残して in_/out_ を足す形に。
7. **`@N` を Go の `flow check` にも**（go/internal/flow/check.go:252 が mark を見る）。`@x`・`@1`・片割れを JVM 前に落とす。ここが無いと書き間違いは jar を作った後に分かる。
8. **flowTake の互換**。rpg-starter・retro3d-horror の VideoRender が `VideoOut.flowTake` と `#played` で音を混ぜる。`played` は今まで通り区間の全フレーム（倍速でも間引かない）と明記し、聞く列は新しい欄 `heard` に分ける（played を間引くとこの 2 本の音の長さが狂う）。範囲外の雛形もコンパイルが通ることを確かめる段に入れる。
9. 事実の訂正: `devbox.lock` は game-starter（2D）にだけある。3D には無い。

## 直すとよい点

- **壊れた mp4 を残さない**: Encoder の出力は `<名前>.part.mp4` に書き、終了コード 0 で rename。GPU の途中で落ちて Soft へ移る時も part を消す。
- **Encoder の outputs に `-vf` を入れない**（startOne が `-vf vflip` を outputs の前に置く。後ろの -vf が勝つと上下が逆）。偶数そろえは GPU の道では engine がしている（tape.mk:15 の注）。
- **FFMPEG が動かない時は 1 行言ってから次へ**（明示した物を黙って飛ばさない）。受け入れの「`FFMPEG=/nonexistent` で 2」は、この Mac では engine の devbox の ffmpeg が見つかって 2 にならない。止まる所は go の単体テスト（探す場所を注入）で確かめ、受け入れからは外すか `PATH` と探し場所を空にできる口を足す。
- **全部の入口に効かせる**なら、bin/headless-run が FFMPEG 未設定の時だけ `fge ffmpeg --path` で埋める案（sound-novel・rpg の make video・直呼びの黙った Soft 落ちも消える）。費用は -version 1 回。
- 音: 区間のつなぎ目と無音の切り替えで鳴る「プツ」を数 ms のフェードで消す。音の無いゲームは無音の音声トラックが入る旨を §1 に 1 行。
- `--view` は雛形 2D・3D の FlowVideo が FLOW_VIEW を見ない（FlowVideo.flix の WhyNot）。今回は外す（M5 へ）。
- 名前: Go は `videoclip`・env は `FLOW_CLIP`・Flix は `Flow.Cut`。engine_world に `Clip`（TestClip）が既にあるので Flix 側は `Flow.Segment` か `Flow.Cut` のままで、文書の語を「区間（segment）」にそろえる。
- 新しい .flix は src/ と engine_full/src の symlink が要る（`make check` の sync-root-src-missing と `make sync-engine-full`）。段取りに 1 行。
- writeFlow を消す時に docs/flow.md・agents-pack/guide/test-flow.md の keywords（writeFlow）・docs/api-digest も直す（ベンチのゲームの AGENTS.md の語にも writeFlow が出ている＝配った guide の語）。
- M4 の vocab の再生成は java を回すので、「M2・M3 と並べてよい」は「java を回す時だけ順番」と書き足す。tape.flow の冒頭コメントの `bin/fge video` は M3 が入ってから。

## FLOW_CLIP（観点 2）

入口を全ゲームに足さずに済む利は大きく、env 分けは妥当。隠れた分岐にしないために: ① 分ける所を純粋な `clipOf(env): Option[ClipSpec]` に切り出し 1 箇所に、② 始めの 1 行で道を言う、③ Go が ②の行で確かめる（必ず直す 3）。Flix の clip 道は engine_full にテストが無いので、受け入れ 1 回が唯一の確かめ — 区間・間引き・聞く列の計算を Flow.Cut に寄せ切る方針は正しい。

## 層（観点 3）

Flow.Cut を engine_world に置くのは正しい（Flow.Played・Outcome が engine_world・純粋・テストの置き場がある）。VideoOut（engine_full）から呼ぶのは下向きで問題なし。engine 側へ動画の知識を持ち込まない。

## 人に決めてほしい点への推奨

1. 探し順: **FFMPEG（動かなければ 1 行言う）→ PATH → ゲームの根の devbox → engine の devbox → main の checkout の devbox → /opt/homebrew/bin・/usr/local/bin → /nix/store（版の新しい物）**。明示が先で良い。
2. 倍速の音: **無音で良い**（つなぎ目のフェードだけ足す）。atempo は M5。
3. mark 無しは全体: **賛成。ただし「in_/out_ の組が 0」と定義**し、1 行で知らせる。
4. progress: **見本の probe は置かない**。既存の probe（`x`）で `until x>=<値> max 20` を tape.flow に 1 つ書き、コメント 1 行「進みを待つ probe は E2e.flix に足す」。x ÷ 幅の progress は置き換えられずに残り、意味の無い値が雛形から全ゲームへ写る。
5. devbox.lock: **雛形の devbox.json に ffmpeg を足さない**（足すと新しいゲームごとに devbox install が ffmpeg を取りに行き、ベンチの時間に効く・lock も 2D だけ直すことになる）。代わりに探し順と止まった時の文（`devbox add ffmpeg`・`brew install ffmpeg`・`FFMPEG=`）で足りる。これで 5 は不要になる。
