# plans/novel-tape-plugins.md 第 2 版 — レビュー 2 回目（2026-12-06）

読んだ物: 第 2 版の全文・review1・gates.json・engine_world / engine_tools の flix.toml・mk/tape.mk・docs/api-digest（Flow・Flow.Cli・App・Annotate）。java・go・make・flix・refactor は打っていない（.flix に grep は 0 回）。
レビューは最大 3 回なので、残る指摘はここで全部出す。3 回目は下の must の直しを照らすだけにしたい。

## 点数: 79 / 100（1 回目 68）

上がった所: 外の欄の表を芯から消した。pub の一覧を作り直し、既存の口の拡張（Flow.Cli・Annotate.hits）を先にした。§10 は今の門の仕組みで書けている。release がほぼ縮まない事を正直に書いた。Bevy との比べ（§6.5）は、実行時の仕組み（schedule・動的な Resource・SystemSet の順）を写さない判断ができている。
残る減点: 静止画の書き手の置き場が層の向きと合わない。頁が動画を知る件が、人へ上げる一覧から黙って落ちた。agent-eval の測り方は、合否の線（1.1 倍）がぶれの中に埋もれる。

## 1 回目の must が直ったか

| # | 1 回目の must | 第 2 版 | 判定 |
|---|---|---|---|
| 1 | 芯が外の欄を知る | `outerFields` を消した。芯は知らない欄を通す。外の欄は外側の package が持つ | **直った**（tape.json と go の検査は直った。頁 template.html は新 must 1） |
| 2 | 芯だけの頁の絵 | 芯が 0.5 秒ごとの静止画を書く（勧め）。人へ上げた | **方針は直った**。置き場が成り立たない（新 must 2） |
| 3 | pub の数・重なり | 5 行に作り直した。cursorProbe・hits3d・TapeRun を消し、Flow.Table の欄と Flow.Cli を先にした | **直った**（細かい所は should 1・2） |
| 4 | §9 が今の門で書けない | runs を 4 つの名前に直した。tape-check と web-load-check は release に残す。差で選ぶ release を段 G として人へ上げた | **直った** |
| 5 | peers の書き方 | `deps` を骨組みの Ctx に最初から持たせる。値は step の前の State | **直った**（型で守る形にできる・should 3） |
| 6 | mixer の向き・口 | B1a で読む。口の表に `mixer` を足した。成り立たなければ実例は fixture。Cmd 案を比べた | **直った**（段で読む形として受ける）。ただし Cmd 案 2 は前に決めた事を覆すので人へ（下の人へ 2） |
| 7 | 予約語 | `run` → `played`・`from`/`to` → `startFrame`/`endFrame` | **直った**。第 2 版のコードに新しい予約語は無い（下の表） |

## 新しい must（3 つ）

1. **頁（template.html）が動画と公開を知る件が、人へ上げる一覧から落ちた**。第 1 版の決め 4（頁を 2 層に割るか）が §13 から消えた。一方で §12 は「2 層に割らない」を決め済みのように書き、§4 は芯の package `tape` に置いた頁が「video なし → 静止画」「playUrl・start（はじめから遊ぶ）」を出し分ける形のままにしている。芯の package が動画の再生と Pages の URL の扱いを持つので、決め 3 に触れる。
   直し: どちらかを書く。(a) 頁の芯（静止画・帯・付箋・書き出し）は `tape` に置き、動画の再生と「遊ぶ」のボタンは外側の package が足す差し込み（頁の決まった位置に script を 1 つ足す・欄が無ければ何もしない）にする。(b) 今のとおり 1 枚に置き、「芯の頁は外の欄があれば使う所まで知ってよい」を決め 3 の例外として §13 に戻して人に聞く。勧めは、手間が小さい間は (b) を人に聞く事。

2. **静止画を `Flow.Cli` で書く道は層の向きと合わない**。`Flow.Cli` は engine_world にあり、コマを絵にする描き出し（HeadlessRender・SoftRaster）は engine_tools にある（engine_tools が engine_world の上。逆向きには呼べない）。今の FlowVideo も、ゲームの headless の入口（`$(HEADLESS_RUN) FlowVideo.play`）から engine_tools の描き出しを呼んでいる。§13 の 1 で静止画を芯にする（勧め）なら、§3 の 2「pub なし」は成り立たない。
   直し: A0 ③ を待たずに今書ける。静止画を書く入口は engine_tools に 1 つ要る（例 `FlowShots.main(app)`・pub 1）。各ゲームの headless の入口から呼ぶので、game.mk か agents-pack に 1 行の配線が要る（「どのゲームにも付く」の手数。§9.2 の測りの対象）。`Flow.Cli` の `FLOW_TAPE` は、静止画を書かない tape.json だけの道として残すか、入口を 1 つにまとめるかを決める。§3 の数・§9.1（engine_tools は web 版に載らない）・A2 の見積をこれに合わせる。

3. **agent-eval の測り方では 1.1 倍を見分けられない**。
   - 1 回ずつの測りは、1.1 倍よりぶれが大きい。skeleton 計画 §2.5 は、1 回ずつで決めてよいのを 0.5 倍以下に限り、それ以外は各 2 回の平均で 0.7 倍を線にした。§9.2 にも回数（基準・各段とも 2 回以上）と、ぶれの扱い（基準の 2 回の差が 10% を超えたら線を広げる）を書く。
   - C2 の後は、ノベルの見た目（C3）がまだ骨組みに無く、同じお題のゲームが作れない。測るのは C1 の試作（向きを見るだけ）・C4・C5 の後にする。
   - 「超えたら切り分けを戻す（統合して 1 つにする）」は、`novel` が既に 1 つなので何を戻すのかが分からない。戻し先を書く（例: `fge new --genre novel` が骨組みと Plugin を展開した 1 フォルダを作る形・sound-novel-starter を残す、のどれか）。
   - 費用（1 本の $・回数）と、重い処理を同時 1 人にする決めの中で流す順を書く。
   - 「`plugin add` の呼び出しが 1 回」は、段 H（`fge new --genre novel`）を入れると 0 回になる。線は「0〜1 回」に。

## should

1. **Tape の表を `Flow.Table` に入れると、表を使うゲームの配る wasm に Tape の型と関数が載る**。ゲームの `Game.app` は実機・flow・テストで共通で、`withFlow(E2e.table)` は配る版にも入る。呼ばないゲームは §9.1 で守れるが、テープを使うゲーム（A2 の game-starter・novel）は、開発の道具の closure（lines・objects…）を配る版に積む。代わりの案: Tape の表は `Flow.Table` に入れず、headless の入口（must 2 の engine_tools の入口）へ引数で渡す（`FlowShots.main(app, tapeTable)`）。すると配る版からは届かず、`Flow.Table` の pub の形も変えずに済む（§3 の 1 が消える）。A0 ② で比べる。
2. **`Flow.Table` に欄を足すのが「波及しない」は確かめていない**。`{ … | Flow.emptyTable() }` を使わずに record を丸ごと書いている所があれば壊れる。A0 で `bin/fge refactor usages --receiver Flow.Table --what pattern` と、組み立てている所を洗う（should 1 を採るなら要らない）。
3. **`deps` を型で守る（人の言 (d) の Flix の強み）**。§6.1 の「`deps#<名>` を requires 無しで読んだら字の検査で止める」は字の検査に頼っている。生成器は Plugin ごとに呼び出しを書くので、requires に書いた相手の State だけを詰めた record（`{ mixer = s#mixer }`）をその Plugin の `deps` に渡せる。そうすれば requires に無い相手は欄が無く型エラーで止まり、字の検査は要らない。ただし Ctx に `deps` を持たせると Ctx の型が Plugin ごとに変わるので、`deps` は Ctx の欄でなく step の引数にする（`step(ctx, res, s, deps)`・requires の無い Plugin には生成器が渡さない）。「requires の無い Plugin だけなら Unit」の記述も、全部の State を入れる形だと 0 個の時しか Unit にならず食い違うので、この形で直る。
4. **Cmd 案 2 の型の作り**: Flix には開いた和の型が無いので、「`Cmd` を型変数にして骨組みが運ぶ」は書けない見込み。書けるのは、生成器が閉じた enum（`Plugins.Msg { case Mixer(Plugin.Mixer.Cmd) … }`）を作り、宛先の `apply` へ振り分ける形。また、いつ当てるか（全員の step の後・足す順・当てた結果は次のコマの `deps` で見える）を書く。B1a の読みの項目に入れる。
5. **`Tape.Played` は `Flow.Played`（1 コマの記録）と同じ名前で中身が違う**。読み違えるので `Tape.Run` か、`Flow.Outcome` をそのまま受ける形（`toJson(table, outcome)`）に。新しい型を足さずに済む。
6. **芯の effect の守り（§6.5 の 1）の穴**: 型の照合だけだと、`unchecked_cast` で effect を消した呼び出しは何もせず通る。lint の 1 行（`engine_world/src/Tape*` で `unchecked_cast`・Java の import を止める）を A1 の確かめに足す。api-digest の照合は、生成物の `## Tape` の節の行に `\ ` が無い事を見る go テスト 1 本で足りる。
7. **`plugin-check` を precommit に入れる重さ**: 1 つずつ差して flix test を回すのは java の重い処理で、コミットのたびに 1〜2 分かかり、他の担当の check と重なると RAM の決めに当たる。precommit は「plugins/ を触った時だけ・生成器の go テストと check まで」にし、1 つずつ差す flix test は manual と release に分ける。
8. **`Dialogue.lines = w -> List[Line]`**: 台本の行は World が進んでも変わらない（Res の dialogue）。コマごとに呼ぶと重い。`lines = List[Line]`（表を組む時に 1 回）にし、変わる物は `cursor`・`choices` だけ w から引く。
9. **tape-check の `select: package`**: tape-check はどのパッケージの gates にも入っていない（engine_web の gates にはある）。input で選ぶなら `select: code` か input だけで足りるかを、gates.json の他の input を持つ門と同じ書き方にそろえる。
10. **見積**: 86〜108 h のうち、C2・C3（各 12〜16 h）は実績の無い推測のまま。C2 の前に人へ戻す時に、C1 の実時間から見積り直す、と段の表に書く。段 G・H を除いた合計である事を §0 にも 1 行。
11. **細かい所**: §1 の表は「Flow.Cli に足す」、§3 の 1 は「Flow.Table の欄」、must 2 の後は engine_tools の入口になり、置き場の言い方が 3 つに割れる。must 2 を直す時に 1 つにそろえる。§9.1 の「web-load-check-2d（rpg-starter）」は rpg が bench へ移った後の名前を書く。

## 人へ上げる判断（第 2 版の §13 に足す物）

1. **頁が動画・公開を知ってよいか**（must 1・第 1 版の決め 4 を戻す）。
2. **Plugin が相手宛ての Cmd を返してよいか**（§6.5 の案 2）。skeleton 計画 §8 と plugin-row-contract §7 の「部品は命令を足さない（命令は骨組みが決める）」を覆す。B1a の後に、成り立った時だけ聞く形でよいが、覆す事を §13 に明記する。
3. **静止画を書く入口を engine_tools に 1 つ足し、各ゲームの headless の入口に 1 行の配線を足すか**（must 2・pub 1 の相談）。

## 人の方針 (a)〜(d) に照らして

| 方針 | 第 2 版 | 判定 |
|---|---|---|
| (a) Tape を呼ばないゲームの wasm に届かない | 既定は None・Flow.Cli からだけ届く・「Tape.* が wasm に 0 本」の検査を足す。実行時の旗で分岐しない | 呼ばないゲームは守れる。使うゲームの配る版に載る件は should 1、静止画の入口を engine_tools に置けば web 版には元から載らない（must 2） |
| (b) agent-eval で 1.1 倍を超えたら戻す | 基準を C0 で取り、C2・C4・C5 で測る | 回数・測る時・戻し先が足りない（must 3） |
| (c) 関数型の利点 | 芯の pub に外の effect が無い事を型で見る・Plugin 間の書き込みを Cmd の値で返す | 方向は良い。unchecked_cast の穴（should 6）・Cmd の閉じた enum の作り（should 4）・deps を型で守る（should 3） |
| (d) Bevy の実行時の仕組みを写していないか | Plugin の build(app)・Events のキュー・動的な Resource・SystemSet・並列の schedule を写さない、と表で決めた | 写していない。残るのは `deps` の字の検査で、これは型で止められる（should 3 が Flix らしい形） |

## 予約語の確かめ（select・project・eff・spawn・region・from・run・forall）

第 2 版のコード例と欄名（`played`・`deps`・`exclusive`・`timeScale`・`save`・`input`・`view`・`messageBox`・`startFrame`・`endFrame`・`Plugin.Cmd.Mixer(SetVolume(...))`）に当たる語は無い。`from`・`to` は tape.json の JSON の鍵（文字列）としてだけ残り、Flix の欄名には使わない、と §2 に書いてあるので良い。

## 削る案（このレビューで一番大事な観点・人の言 12-06）

人の言: 「見積が大きすぎるのは危険な合図。出来上がる物が複雑すぎる可能性がある。シンプルな形に落ち着ければ、機械的にできる所が増えて短くできるはず」。
第 2 版は 86〜108 h。上の must 3 つも、ほとんどが複雑さから出ている（静止画の別の道・agent-eval の線・Plugin 間の Cmd）。削れば must 自体が消える物が多い。

### どこが重いか（第 2 版の見積の内訳）

| 塊 | 見積 | 中身 |
|---|---|---|
| ノベルを 2D 骨組みの上の Plugin に載せ替える（B2・C0〜C5） | 約 40〜50 h | 骨組みに独占の口を 15 以上足す・60 近いファイルを移す・reference 35 枚の画素差 0・agent-eval を 3 回 |
| Plugin の仕組みの取り込み（B0）・requires（B1a・B1・deps・Cmd 案 2） | 約 14〜18 h | Python から go への書き直し・依存の宣言・順・循環 |
| テープの芯（A0〜A8） | 約 20〜24 h | 型と toJson・静止画の別の道・2D と 3D の選び・go |
| 外側（D1〜D5）・門 | 約 11〜12 h | package の分割・組み合わせの確かめ |

重さの 6 割は「ノベルを別の骨組みへ載せ替える」と「Plugin の依存の仕組み」で、テープを engine の基礎機能にする本題（決め 2・3）からは外れている。

### 最初の版に要らない物（削る）

1. **ノベルを 2D 骨組みの上の Plugin に載せ替える（B2・C0〜C5・独占の口・agent-eval の 3 回・plugin-check・bench/novel_plugin）**。notes §4 の結論どおり、ノベルは World・Res・View を丸ごと持つ「別の骨組み」。決め 1 は「必要なら分解」なので、最初の版ではノベルを今のスターターのまま残し、そこからテープの糸だけを抜いて engine の口へ移す。ノベルの中の任意の機能（Credits・Rail・Gate など）を Plugin にするのは、Plugin の仕組みが main に入った後の別の計画にする。**人に決めてもらう一番大きな削り**（下の人へ 4）。
2. **requires・deps・Plugin 間の Cmd（B1a・B1・§6.5 の案 2）**。依存の要る 2 つ目の部品が出るまで作らない（skeleton 計画 12-05 夜の決めと同じ）。mixer の切り出しも不要になる。人へ 2 の「命令を足さない」を覆す件も消える。
3. **B0（fge-addon.py の go への書き直し）**。skeleton 計画の段 3 の物。この計画の見積から外す（依存として書くだけ）。上の 1 を削れば、この計画は B0 を待たなくてよい。
4. **段 G（差で選ぶ release）・段 H（`fge new --genre`）**。本題の外。
5. **3D の物の選び（A5）**。2D で id・矩形の形が固まってから、`Annotate.hits` を広げる小さい段として後で足す。
6. **0.5 秒ごとの静止画の別の道（must 2 の元）**。下の「まとめる」の 1 で、今の FlowVideo がしているコマの書き出しを engine_tools へ移すだけにする。新しい書き出しの形を作らない。
7. **芯だけ・芯＋動画・芯＋動画＋公開の 3 通りの確かめ（D5）・口の文書の 1 枚（D4）**。tape.json の欄は go のテストで固め、文書は docs の既存の頁（plans/tape/spec.md を docs へ）に欄の表を足すだけにする。

### 1 つにまとめられる所

1. **書き出しの入口を 1 つに**: 「Flow.Cli の `FLOW_TAPE`（tape.json だけ）」と「静止画を書く engine_tools の入口」を分けず、今のノベルの `render/FlowVideo.flix` の汎用の部分（flow を流す → コマの PNG と音 → tape.json）をそのまま engine_tools の 1 つの入口（例 `FlowVideo.main(app, tapeTable)`）へ上げる。中身の大半は移すだけ（機械的）。コマを書くのは今と同じなので、動画にするのは外の ffmpeg（mk/tape.mk）のまま。芯（engine_world の `Tape`）は純粋な型と toJson だけで、ffmpeg・Pages を知らない。engine_tools は web 版に載らないので、§9.1 の wasm の守りは作りだけで満たせる（`Tape` の型は表を渡す側にしか現れない）。
2. **表の渡し先を 1 つに**: Tape の表は `Flow.Table` にも `App` にも入れず、上の入口の引数にだけ渡す。`Flow.Table` の pub の形は変えない（第 2 版 §3 の 1 と should 1・2 が消える）。
3. **go の検査を 1 つの直しに**: required を「あれば」にし、知らない欄は通す。これだけで一般のゲームの tape.json が通る。package の分割（tapevideo・tapepublish）はファイルを動かすだけの機械的な作業として 1 段にまとめ、import の検査もその段で足す。

### 既存の口の拡張で済む所

- 物の選び: `Annotate.hits`（既存）＋ `Hit` の欄 `id`。自動 id は Internal。
- 音の注釈: `App.TraceStep` の sounds・sustained（既存）。何も足さない。
- scenes・probes: `Flow.Outcome` の marks と `Flow.Table` の probes（既存）。
- 流す: `Flow.play`（既存）。入口は FlowVideo を移すだけ。
- 「ここから遊ぶ」: 既存の `App.withStarts` の引数を `Dialogue.play` で渡すだけ。

### 削った後の段と見積

| 段 | 何を | 動く物（確かめ） | 見積 |
|---|---|---|---|
| S0 調べ | flow の画面で `Annotate.hits` の `sizeOf` が引けるか・FlowVideo と TapeOut のどこが汎用か（refactor の outline・usages で線を引く） | 移す関数の一覧を notes へ | 0.5 h |
| S1 芯の型と toJson | engine_world に `Tape`（型・純粋な toJson・fnv1a・emptyTable）。TapeOut の汎用部分とセリフ部分を移す。golden で一致を見る。`Tape` に effect が無い事・`unchecked_cast` が無い事の確かめ 1 行 | golden と字まで同じ | 3 h |
| S2 入口を engine_tools へ | FlowVideo の汎用部分を engine_tools の入口へ。game-starter に `e2e/tape.flow` と mk/tape.mk の include | **ノベル抜きの 2D ゲームで tape.json とコマが書け、`make tape` で頁が開く** | 3 h |
| S3 go を「あれば」に | required を任意に・知らない欄は通す・`schema: 2`・頁の帯の出し分け（dialogue・video の有無） | 芯の欄だけの fixture で頁が開く・今のテープも通る・tape check 1 回 | 3 h |
| S4 物の選び（2D） | `Hit.id`・自動 id・`objects` の上書き | 2D の付箋で物が id で出る | 2 h |
| S5 ノベルを口に乗せ替える | sound-novel-starter の TapeOut・TapeJson を消し、`Tape.Dialogue` を組む小さい関数と入口の呼び出しへ（編集中の 6 ファイルが落ち着いてから） | 移行前の tape.json と字まで一致・`make tape` が通る | 3 h |
| S6 go の package を割る | strip・shrink → tapevideo、publish・index・prune → tapepublish（ファイルを動かすだけ）・import の検査 | go テスト緑・芯が os/exec を import しない | 2 h |
| S7 門と文書 | gates.json の input を新しい package 名へ・tape の欄の表を docs に | gates の go テスト緑・check-refs 緑 | 1.5 h |

**計 約 18 h**（第 2 版の約 2 割。目標の半分以下）。S1・S2・S4・S5 は Flix の担当 1 人、S3・S6・S7 は go の担当 1 人で、同時には流さない。S0〜S4 は編集中の 6 ファイルに触らないので今から始められる。

足す pub: `Tape` の型の束（Table・Dialogue・Line・Speaker・Choice・MessageBox・ScreenObject）と toJson・fnv1a・emptyTable、`Annotate.Hit` の欄 `id`、engine_tools の入口 1 つ（`FlowVideo` の名前は動画を連想させるので、置く時に `FlowCapture` など中身に合う名前を相談）。

### 削った形の点数: 約 87 点

- 消える must: must 2（静止画の別の道 → 入口を 1 つにまとめる）・must 3（ノベルのスターターが変わらないので agent-eval の線は要らない。S2 の後に `fge new` からテープを足す手数を 1 回だけ見れば足りる）。
- 残る must: must 1（頁が動画・公開を知ってよいか）だけ。人に聞いて決まれば、この形は 90 点前後。
- 減点の残り: ノベルの Plugin 化を先へ送るので、決め 1・決め 4 の ② は「最初の版ではしない」と人の了承が要る。3D の物の選びが後になる。

### 人へ上げる判断（削る案の分）

4. **ノベルを 2D 骨組みの上の Plugin にするのを最初の版から外し、スターターのまま残してテープの糸だけを抜くか**（勧め: 外す。約 60 h が消え、テープの本題は全部残る。Plugin 化は Plugin の仕組みが main に入った後、ノベルの任意の機能から別の計画で）。
5. **requires は依存の要る 2 つ目の部品が出るまで作らない**（勧め: 作らない。skeleton 計画の 12-05 夜の決めに戻す）。
6. **静止画の別の道を作らず、今の FlowVideo のコマの書き出しを engine_tools へ移すだけにする**（勧め: そうする。芯は純粋な型と toJson のまま、決め 3 も守れる）。
