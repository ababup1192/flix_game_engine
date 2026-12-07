# plugin 引き継ぎメモ

## 段 P0-計画（読む・書く）済み
- 読んだ: scope-guide §10・notes・layers.json の roles・Makefile sync-layers（bin/sync-layer.sh）・engine_world/flix.toml の mount の事情・engine_full の src が symlink 集約・agents-pack/manifest.json・agentdocs の Names/drawing・templates の project.json。
- 数: engine の他 src から talk 候補への参照は Flow→Yarn だけ。RichText←UiDialog・Yarn。索引は 18 ファイル古い。templates は索引外（.yarn があるのは sound-novel・rpg・retro3d の 3 つ）。usages は --cached が無い（search・show・outline だけ）ので refs.tsv を python で数えた。

## 推し
- 案 B: plugins/<名前>/ を層の 1 つとして .layers に束ね engine_full 1 本に集約。「入れる」はメタ（scope・guide・AGENTS 節・お題）を開く事。別 fpkg は mount 制約で不可。
- 段 P0〜P6 で約 3.5 日（P0 は java なしで今すぐ）。次: レビュー役の採点 → 人へ 3 問。

## 調べ物（形の案は保留・計画 1〜3 節は書かない。先に書いた全文の下書きは scratchpad の plugin-draft-full.md に退けた）

### 使い手・逆向き・壊れる物（talk）

### 4.1 Mod ごとの使い手（engine の中。索引 2026-12-07 08:59・その後に直した 18 ファイルあり）
| Mod | engine の他の src からの参照 | test ファイル | 行き先 |
|---|---|---|---|
| Yarn | Flow（`escape` 1 か所）＋ Yarn 系の中（YarnCommands・YarnRunner・YarnStorage） | 5 | talk |
| YarnRunner | 0 | 4 | talk |
| YarnCommands（Param 含む） | 0（Param は自分の中） | 1 | talk |
| YarnStorage | YarnRunner だけ | 2 | talk |
| RichText | UiDialog・Yarn だけ | 3 | talk（決定済み） |
| UiDialog | 0 | 1 | **未定**（別の担当が templates の使い手を数え中） |
| UiTypewriter | UiDialog だけ | 1 | **未定**（UiDialog と一緒に動く） |
| Journey・Calendar | 0 | 各 1 | engine のまま（rpg 以外も使う。決まりは rpg を切り出す段） |

templates の使い手: 数えていない（templates は索引の外で、数えには `cd templates/<名前> && bin/fge refactor usages` = java が要る）。分かっている事: `.yarn` の台本が **sound-novel-starter・rpg-starter・retro3d-horror-starter**（assets/talk）にある=この 3 つは Yarn 系の使い手（retro3d は数えるだけで触らない）。game-starter・game-starter-3d に .yarn は無い。

### 4.2 逆向きの呼び出し（engine→talk 候補）の一覧
1. `Flow.vocabJson` → `Yarn.escape`（Flow.flix:213 付近・`quote` の中の 1 か所）。直し先は **engine/core の JsonCodec の「文字列を JSON に逃がす口」**（無ければ足す。scope-guide §10.2 と同じ）。Go 側 `go/internal/yarn` が `Yarn.escape` と同じ規則かは、移す前にテストで固定（書く物は Flow の vocab.json の出力 golden 1 本）。
2. 他は索引に出ない（test→Yarn は許す側）。Flow は `bin/fge flow check` の語彙を作る Mod で、`Yarn` を呼ぶのは escape の 1 件だけ。

### 4.3 壊れる物
- **テスト**: TestYarn* 5 本・TestYarnRunner 4・TestYarnCommands 1・Yarn 系の storage 2・RichText 3 → `plugins/talk/test/` へ移す（`make test-talk`）。TestUiDialog 系は未定。
- **digest（docs/api-digest.md）**: Yarn 系の宣言行 約 85〜95 行。生成器は変えず、置き場の列だけ変わる（scope-guide §7）。
- **layers.json**: `story` の役の summary（Yarn*）・`ui` の summary（RichText）・`frozen.unusedPub` の Yarn 系 5 本・stage2Moves・sources の path。**Mod 名は変えない**。
- **layers の package 一覧（Makefile の LAYER_PKGS・engine_full/flix.toml・.layers・stage-engine.json）** に `plugins/talk` を足す。fpkg の中身は同じ名前の Mod。
- **テンプレ**: 名前が変わらないので .flix は壊れない。壊れうるのは `sync-agents` の差し込みと AGENTS.md の節（game-starter・game-starter-3d は plugins 空 → talk の節が消えるか確認。今は topics all のため全部入っている=扱いは scope-guide S4 と合わせる）。
- **agent-eval**: novel・talk のお題（engine.json の約 18 行）を束へ分ける。agent-eval-refresh の組と衝突しないよう、あの組が終わってから。
- **docs**: docs/novel.md・docs/layers.md・module-index の置き場の列。`make check-docs-sync` が見る物は段の中で直す。


- templates の使い手の数は未取得: `bin/fge refactor usages` が java を使い、.flix に grep は禁止のため。分かるのは .yarn の台本の置き場だけ（上記 3 テンプレ）。P2 で数える。

## 段 N（人が前の計画を持ってきた・12-07）済み
- 読んだ: plugin-structure-1207.README・templates-out（§1・§4・§6・§7）・novel-tape-plugins（§8）・plugin-row-contract（§0〜§3）・engine-skeleton-recipes §4。
- plans/plugin.md を「talk を親にした talk・novel の Plugin 化」として書いた。scratchpad の下書き（案 B 同一 fpkg・plugins/talk を層に）は捨てた。前の計画（写して 1 行足す・Plugin 統一・engine 拡張は相談）が優先。
- 食い違い → 問い 3: ①写す方式と Mod 名を変えない（talk は同梱・novel は写す）②受け口の前後 ③親子の守り方（検査か型か）。
- App の今の口（outline）: withView・withHudView・addClock・addOutput・withMixer・withCloseRequest・withLoadGate・withMouseButtons・withStarts・withDocTable ほか。「要」7 行は新しい口の前に今の口で足りるか S0 で確かめる。templates の使い手はまだ数えていない（java が要る）。

## 第 1 レビュー（opus・12-07）済み: plans/plugin.review1.md・72 点。必ず直す 5: ①問い 1 の推しが捨てた案 B と同じ書き方→Plugin の 2 種類（code: engine|copy）を仕様に ②UiDialog・UiTypewriter も talk へ（RichText だけだと UiDialog→RichText の逆向き）・plannedOrigin.talk に 3 本足す ③§4 は engine の pub と 2D 骨組み・生成器の口を分ける（engine 0 の見込み・withView を包む案と novel が withMixer を呼ぶ案は消す） ④2D 受け口の段が無い ⑤talk の uses ["ui","audio-time"] は S0 の検査で止まる・PluginDecl と plugin.json をつなぐ。
- 次: 親が 5 つを本文へ直して第 2 レビュー。問い 1〜3 の推しの向きは妥当（理由と範囲だけ直す）。

## 第 2 版（review1 72 点の必ず直す 5 点）済み
- M1 `code: engine|copy` の 2 種類を仕様に（talk=engine・novel=copy）・M2 UiDialog・UiTypewriter も talk へ（使い手は game-starter で 0）・plannedOrigin に RichText・UiDialog・UiTypewriter の 3 本・M3 §4 を「今ある口で足りるか」の表に（engine の pub 0 の見込み・App を触る代替案は消した）・M4 T2b（2D 受け口・6〜10 h 推測）・M5 宣言例を S0 の scope 名だけに・T2a で plugin.json→PluginDecl をつなぐ。
- scope の絞りは止まった（S0 の足場だけ残る）。本計画は絞りに頼らない: 入れない Plugin の節を隠すのは Plugin の差し込みで。問い 2・3 の理由を直した。T1 は JsonCodec の索引を作り直してから（--cached では引けない）。

## 第 2 レビュー（opus・12-07）済み: plans/plugin.review2.md・77 点。M2・M4・M5 は直った（engine→talk 7 Mod の参照は Flow→Yarn.escape の 1 件で凍結 1 のまま）。必ず直す 3: A §0 の「layers の層にする案を捨てた」が code:engine の実体と食い違う（layers の package 追加として問い 5 へ）B 入れていない Plugin の guide・AGENTS 節を隠すのは人が止めた絞りに当たる（問い 4 へ・uses と engine の欄は効き先が無い）C §4 #16 の Save・SaveKey は無い（SaveFormat・SaveManager・Persistence）・§1 の呼ぶ先を refs の実物に・JsonCodec は旧置き場で索引にあり逃がす口は無い → Flow.vocabJson を Json の値で組む案（pub 0）。
- 次: 親が A〜C を直し、問い 2 を選択肢 (a)(b)(c) に・問い 4・5 を足して人へ。合計見積（約 70〜88 h・段 7 は二重に数えない）を書く。

## 人の決定（12-07・第 2 レビュー 77 点の後）
- Plugin は 2 種類（`code: engine|copy`）。talk は engine 同梱で Mod 名そのまま、novel などは写す。
- plugins/talk は engine_world の上の layers の package として足す（層の構えの変更として人が承認）。
- talk を出す時期: plugin.json を読む物（T2a）と差し込み口だけ先に作ってから出す（段 7 の全部は待たない）。
- 入れていないゲームでも guide の行・AGENTS の節は隠さない。行に Plugin 名と `bin/fge plugin add <名>` の案内を付ける。
- 呼ぶ向きの守りは refs を数える検査（推しどおり・型の deps は後）。

## 第 3 版（review2 77 点＋人の決定）済み
- A layers の package として足す（承認済み）に書き直し。B 隠す仕様を消し guide の行に Plugin 名と `plugin add` の案内。uses は検査と案内文だけ・engine は版の下限。C #16 は SaveFormat・SaveManager・Persistence・talk の呼ぶ先を refs の実物に・Flow.vocabJson は Json の値（engine の pub 0）。T3 の前は T2a と差し込み口だけ。合計 70〜88 h。問いは 2 つ（engine 欄を入れるか・案内の置き方）。

## 第 3 レビュー（opus・12-07）済み: plans/plugin.review3.md・83 点。A・B・C は直り §4 の口は全部実在（Flow→Yarn の逆向きは 1 件のまま）。直す 3: ①§5 末尾「T2 以降は段 6b の後」が決定 3 と食い違う ②T1 の Json で組む案はキーの順と字が変わり 7 テンプレのコミット済み vocab.json と golden が割れる・読み手は go/internal/flow → Flow に非 pub の 3 行の escape を推し ③engine 種類の plugin add は宣言だけで案内の字が誤解を招く・先に作る add は engine 種類だけ。
- 問い 1 は推しを「今は入れない」へ（使い道が無い）。問い 2 は「題の出力の最後に 1 行」を推しに選択肢を分ける。次: 親が直して人へ。

## 人の決定（12-07・第 3 レビュー 83 点の後）
- plugin.json に engine の版の下限の欄は今は入れない（別に配る時に足す）。
- guide の Plugin の案内は、出力の最後に 1 行（当たった行は変えない）。
- Plugin を作る時に engine の拡張が要る物は、作る前に人へ相談する（人の指示）。

## 第 4 版（review3 83 点＋人の決定）済み
- §5 の順を分けた（T2a・差し込み口・T3 は 6b を待たない／段 7 本体・T2b・T4・T5 は 6b の後）・T1 は Flow の中に非 pub 3 行の escape（読み手は go/internal/flow・Json で組む案は不採用）・engine 種類の plugin add は宣言を残すだけ（先に作るのは engine 種類だけ・「使う」の言い方）・templates-out に足す分 約 20〜27 h・engine 版の欄は入れない・全段の門に「engine 拡張は作る前に相談」・問いは無し。作業ツリーの指摘は誤りなので足さない。
- T1 済: Flow に非 pub の escapeJson を置き Yarn.escape の参照を 0 に。vocab.json 7 本は再生成で差 0。scopes.json の talk.frozenRefs 1→0。bin/fge scope check はこの枝に無い（S0 未取り込み）。
- T2a と差し込み口は済み（51278a1b6）。gates.json に go/internal/plugins/ と go/cmd_plugin を足した。AGENTS は AGENTS.core.md の「共通」表に 1 行だけ（節は立てていない）。plugin check は門に入れていない（門は T2 本体の段）。

## T2b（copy の plugin add と手順の 1 枚）の計画（12-07）: plans/plugin-t2b.md
- 範囲を「copy の add＋手順 1 枚」に切り出し（plugin.md の T2b の骨組みの口は含めない）。決め: src/Plugin.flix は在れば触らず・衝突は元とバイト一致なら済み／違えば止めて --force・全部先に調べてから書く・project.json の plugins へ名前だけ・版は記録しない（再実行で差を見る）・出力は成功時 5 行以内・usage 欄を plugin.json に足す。
- 手順は agents-pack/guide/plugin.md（新しい節）＋AGENTS.core.md の既存 1 行の差し替え。engine の .flix 拡張は 0（go・plugin.json・文書だけ）。見積り 5〜6 h（推測）。
- 人に聞く: 衝突の扱い・版の記録・手順の置き場・usage 欄・AGENTS 行の差し替え時期（Studio 一致検査）。engine 束に plugins/ が入るかは実装の最初に確認。

## T2b 第 1 レビュー（opus・12-07）: plans/plugin-t2b.review1.md・76 点
- 直す 6: ①stage-engine.json に plugins/ が無い（確認済み・足す段を書く）②pluginhint.go・cmd_plugin の「手で写す／engine だけ」の文言が変更一覧に無い ③requires を種類ごとに振り分ける 1 本の walk・先の調べに連鎖全部と project.json ④CRLF を揃えて比べる・出力は ToSlash ⑤二重 mod の走査は写し先自身を除き mod 行から名を取る ⑥入れ子フォルダの扱いを決める。
- 良い所: engine の templates の下で止める・段 4 は作業中の engine を指す・テスト 5 本足す・二重 mod 走査は省ける。
- T2b 第 2 版（review1 76 点の 6 点を反映）: stage-engine.json へ plugins を足す・AddEngine と copy を 1 本の Add に統合（種類で写す／宣言だけ・連鎖の全ファイルと project.json を先に調べる）・CRLF そろえ＋ToSlash・二重 mod は残す（写し先除外・mod 行から名前・test も）・入れ子を丸ごと写す・pluginhint と cmd_plugin の古い案内を変更一覧へ。見積り 7〜8 h。
- 人に聞く（plans/plugin-t2b.md §9）: 衝突の扱い・版の記録・置き場・usage・AGENTS 行の時期（(a)=今回は直さない）・二重 mod 検査を残すか・templates の下で止めるか。
- 12-07 plugin-t2b 第 2 レビュー（opus）: 84 点。6 点は決めとして埋まったが、補足と本文が逆の所（§2.1 平ら・AddCopy・AGENTS.core.md の行と問い 5）を本文へ溶かすこと、統合 Add の混在時の出力と「全部一致・未宣言」の動きを決めることが残り。→ plans/plugin-t2b.review2.md
- 次: 計画を v3 に（補足を本文へ・4 点）。Studio は凍結中で parity は門の外なので問い 5 は (b) で済む見込み。
- T2b 第 3 版（review2 84 点・人の答え入り）: 補足を本文へ溶かし問いを「決まった答え」に・統合 Add の出力（連鎖は 1 行目の中で区切る・usage は頼んだ物だけ・engine 部分だけ「src は写しません」）・全部一致で宣言なしは宣言だけ足す・.DS_Store は check が無視し Add は *.flix だけ・古い engine の文言は engine の根が見つかったかで分ける・--force が越えない止め・templates は filepath.Rel。AGENTS.core.md の行は今回で直す（問い 5=(b)）。
- 次: 実装へ（go を回す担当 1 人・段 1〜4・合計 約 7〜8.5 h 推測）。人への問いは残っていない。

## T2b 実装（12-07・go の段・worktree-agent-ae5215f36e5c12eab）
- 実装済み: plugins.Add（AddEngine を統合・連鎖 1 本の walk・CRLF そろえ・二重 mod・--force）・Decl に usage と Root・Check に置き方の検査（.DS_Store は無視）・cmd_plugin の --force と古い engine の文言・pluginhint を plugin add に・stage-engine.json に plugins・plugin.json 4 本に usage・guide/plugin.md＋agentdocs.Sections に plugin（Split）・AGENTS.core.md の 1 行・README。go のテスト追加。doclookup の TestRecallDev・Tune272 は着手前から床割れ（baseline 同じ）。
- Studio の NewGame.flix 側への影響: AGENTS.core.md の Plugin の 1 行と新しい guide 節（plugin）が sync-agents の出力を変える。Studio は凍結中・parity は門の外。凍結を解く時に NewGame.flix 側へ同じ 1 行と節を入れる。
- T2b 段 4 は未実施: worktree の engine_full 束が古く（別担当の engine の .flix 改名で）make new-game が「HEAD が main に入っていない」で止まる。回避の FGE_ANY_BRANCH=1 は自動判定が拒否したので打っていない。main へ取り込んだ後に main で make new-game GAME=<scratch> を 4 本（vitals・grid-move・grid-pick・platformer-body）順に。
- 2026-12-07 親: T2b を main へ（55515fa48）。新しいゲームへ 4 本を plugin add → check OK・test 77 緑・再実行は「写し済み」。気づき: 出力の「次: 3」の例が全 Plugin で「体力・無敵秒数」のまま（Plugin ごとの例にすると良い）。
