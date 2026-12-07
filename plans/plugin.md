# talk を親にした talk・novel の Plugin 化（次のノベル計画・第 3 版・2026-12-07）

状態: 計画のみ（java・go・make・flix は流していない。数は build/refactor の索引（08:59・直したファイル 18 が未反映）と `bin/fge refactor search|show|outline --cached`。.flix に grep は打っていない）。
元: plans/templates-out.md（§1・§4 の照合表・§6 段 7・8・§7 の #9・#11・#13）・plans/novel-tape-plugins.md（§8 の送り）・plans/plugin-row-contract.md（§6・§7）・plans/engine-skeleton-recipes.md §4・plans/scope-guide.md（§10・S0）。数は plans/plugin.notes.md。

## 第 3 版・review2（77 点）と人の決定への対応表
| 指摘・決定 | 直し | 場所 |
|---|---|---|
| A §0 の「layers の層にする案は捨てた」が code:engine の実体と食い違う | 消した。`plugins/talk` を **engine_world の上の layers の package として足す変更**（人の承認済み）に書き直した。T3 の後は engine→talk を layers の門（凍結 0）が止める | §0・§2.1・§3・T3 |
| B 入れていないゲームで節を隠す仕様は絞りに当たる | 隠す仕様を消した。guide の行に Plugin 名と `bin/fge plugin add <名>` の案内を付ける。`uses`・`engine` の欄が何に効くかを書いた | §2.1・§2.2 |
| C #16 と talk が呼ぶ先と Flow の直し方 | #16 は実物の SaveFormat・SaveManager・Persistence で書き直し、talk が呼ぶ先は refs の実物に合わせ、Flow.vocabJson は Json の値で組む案（engine の pub 0）にした | §1・§3・§4 |
| 人の決定: 時期 | T2a と差し込み口を先に作ってから talk を出す（段 7 の全部は待たない） | §5 |
| 合計・あれば良い | 合計 約 70〜88 h と二重に数えない所を書いた。mixer の重なり・hooks 0・novel の名前・Tape との順を足した | §4・§5 |
| 問い | 前の 3 問は人が答えた。新しい問いは 2 つ | §7 |

## 前の版（第 2 版）の対応表（review1・72 点）
| 指摘 | 直し | 場所 |
|---|---|---|
| M1 問い 1 の推しが捨てた案と同じ形 | 捨てた物は「talk も novel も同じ fpkg に入れる案」と書き直し、Plugin が 2 種類（`code: engine｜copy`）になる事を仕様にし、根拠を 1 行足した | §0・§2.1・§7 問い 1 |
| M2 RichText だけ出すと UiDialog→RichText の逆向き | UiDialog・UiTypewriter も talk へ出す案を推しに。plannedOrigin に 3 本足す | §1・§3 |
| M3 「要」の案に engine の pub が混ざる | 合成は骨組みの中（生成ファイル）でやる決めに合わせ、「今ある口で足りるか」の表に作り直した。App を Plugin が触る代替案は消した | §4 |
| M4 2D の受け口が段に無い | T2b（2D の受け口と bench）を足した（6〜10 h・推測） | §5 |
| M5 宣言例が S0 の検査で止まる・宣言の置き場がつながっていない | 例を S0 の scope 名（core・3d・2d-pixel・web・tools）だけで書き、`plugin.json` → S0 の `PluginDecl` をつなぐ段 T2a を書いた | §2.2・§5 |
| 良い所 1・2・3 | 問い 2 の理由・問い 3 の検査の範囲を直した。T1 の JsonCodec は索引を作り直して確かめる。門に scope check と wasm 不変を足した | §3・§5・§7 |

## 0. 決めと前提
- 人の決め: engine は「プラグインだけ」・templates は 2D・3D の 2 本だけ・名前は **Plugin**・置き場は直下の `plugins/`。**talk を親、novel（と将来の rpg）を子**。子→親だけ呼ぶ。兄弟は呼び合わない。engine はプラグインを呼ばない。ゲームから見える Mod 名は変えない。layers.json に例外で通さない。
- **scope の絞りは止めた**（scope-guide: S1 以降は Mod ごとのまとめと legacy の沈めだけ）。S0 の足場（宣言の型・循環検査・plannedOrigin の凍結）は **Plugin の宣言の検査に使うので残る**。本計画は scope の絞りに頼らない。入れていないゲームでも guide の行・AGENTS の節は**隠さない**（人の決定）。
- 前の計画が優先: 写して 1 行足す（shadcn 流）・Plugin の統一・engine 拡張は相談・合成は骨組みの中（生成ファイル）でやる（row-contract §6・skeleton §4.1）。
- 捨てた物: 「novel も同じ fpkg に入れて全部同梱する案」。残した物は、**読むだけで直さない Plugin だけ**を engine と同梱にする 1 点（§2.1）。
- **layers の変更（人の承認済み）**: `plugins/talk` を **engine_world の上の layers の package** として足す（layers.json の package 1 つ・Makefile の LAYER_PKGS・`.layers` の作業場・engine_full の木・stage-engine.json）。下の層から talk は呼べなくなり、T3 の後に engine→talk を止めるのは layers の門（凍結 0）になる。Mod 名はそのまま・layers.json に例外で通さない。
- 受け口（骨組みへ足す口・生成ファイル・`bin/fge plugin list/add/check`）は templates-out の**段 7**（3D・11〜13 h）。2D の受け口は別（T2b）。T3 以降はその後。

## 1. talk の中身: engine に残すか plugins/talk へ出すか
新しい数: UiDialog・UiTypewriter の使い手は **game-starter 2D・3D で 0 件**。使うのは rpg-starter・sound-novel-starter・retro3d-horror-starter だけ（いずれも talk の子か、別リポへ出る物）。RichText だけ出すと UiDialog→RichText が engine→talk の逆向きになるので、**UiDialog・UiTypewriter も出す**。
| 物 | 他の src から | test | 行き先 |
|---|---|---|---|
| Yarn（本体） | Flow（`escape` 1 か所）・Yarn 系の中 | 5 | **plugins/talk**（先に Flow の 1 か所を直す・§3） |
| YarnRunner | 0 | 4 | plugins/talk |
| YarnCommands（Param 含む） | 0 | 1 | plugins/talk |
| YarnStorage | YarnRunner だけ | 2 | plugins/talk（Save の口は engine に残る） |
| RichText | UiDialog・Yarn だけ | 3 | plugins/talk（決定済み） |
| UiDialog | 0 | 1 | plugins/talk（**新**・使い手 0 件が根拠） |
| UiTypewriter | UiDialog だけ | 1 | plugins/talk（**新**） |
| Timeline・SceneSeq・Clock・Worldline・TextDraw・UiMenu 系 | 多数 | 多数 | engine に残る（汎用） |
| Journey・Calendar | 0 | 各 1 | engine に残す（rpg の Plugin 化の時に決める） |
| guide `talk`（7 行）・AGENTS の節・お題 | — | — | plugins/talk の持ち物（T3） |
| Go 側（`bin/fge yarn`・go/internal/yarn・talk） | — | — | 今は動かさない。plugin.json に「talk の口」の印だけ |
- 出す物は 7 Mod・digest で約 90〜105 行（UiDialog 系の分が増える。数は T1 の索引で取り直す）。**Mod 名は変えない**。layers.json の story・ui の役の説明・unusedPub（Yarn 系 5 本）・置き場が移り先に付いていく。
- **talk が呼ぶ先**（refs の実物）: RichText は Color・FontAtlas・Render・TextDraw・Vec2、UiDialog は UiStore、UiTypewriter は Num、Yarn は DocJson・Fs・JsonCodec、YarnCommands・YarnStorage は Curve・Suggest・JsonCodec、YarnRunner は Clock。**Internal は 0**。YarnStorage は Save を呼ばない（JsonCodec と Suggest だけ）。engine の公開の口だけで足りる（skeleton §4.3）。

## 2. Plugin の宣言と 2 つの種類
### 2.1 `code: engine｜copy`（仕様）
`plugins/<名前>/plugin.json` の欄に `code` を足す。Plugin は 2 種類になる。
| 種類 | 中身の Flix | `plugin add` が写す物 | 例 |
|---|---|---|---|
| `engine` | engine の fpkg に**同梱**（`plugins/<名前>/src` を engine_full の木へ集める。Mod 名はそのまま） | **src は写さない**。guide・AGENTS の節・お題の束を差し込み、project.json の `plugins` に足し、開く scope を計算する | talk |
| `copy` | ゲームへ**写して**ゲームの物にする（shadcn 流）。Mod は `Plugin.<Name>.*` の下 | src・test・assets を写す（skeleton §4.2） | novel |
- 根拠（1 行）: skeleton §4.4 が fpkg を退けた理由は「部品がゲームの Res・World を参照できない・直せない」で、Yarn 系は**ゲームの型を参照しない読むだけの部品**なので当たらない。逆に novel は World・Doc・見た目をゲームが直すので写す。
- 「Mod 名を変えない」は engine 同梱の talk で成り立つ。novel（写す側）は engine の Mod でなく、今の名前（`World`・`Page` など）はテンプレートの物なので当たらない。`Plugin.Novel.*` へ移る名前の扱いは T4 の入口で決める（別リポへ出る sound-novel-starter は今の名前のまま）。
- **入れていないゲームでも guide の行・AGENTS の節は隠さない**（人の決定・絞りは止めた）。guide の案内は**出力の最後に 1 行**（当たった行は変えない）: 例「Plugin talk（engine 同梱）を使う: `bin/fge plugin add talk`」。
- **`code: engine` の `plugin add` は宣言を残すだけ**（`project.json` の `plugins` へ足す・`requires` の親も足す）。**talk は入れなくても使える**（コードは fpkg に入っているので `use` は通る）。「入れる」とは言わず「宣言する」と書く（案内の言い方も「使う」）。`copy` の `plugin add` が src を写す。**先に作る `plugin add` は `engine` の種類だけを受ける**（T2a・差し込み口の範囲。`copy` は T2b 以降）。
- `requires` の相手が `engine` 種類なら、子が `copy` でも親も入る（novel を入れると talk も入る）。

### 2.2 宣言の形と、S0 の `PluginDecl` とのつなぎ
```json
{ "name": "talk",  "summary": "Yarn の台本と会話の進行",             "code": "engine", "uses": ["core"],             "requires": [],       "engine": "" }
{ "name": "novel", "summary": "ノベル（NVL/ADV・既読・テープの口）", "code": "copy",   "uses": ["2d-pixel", "web"], "requires": ["talk"], "engine": "" }
```
- **欄が何に効くか**: `name`・`requires` は循環・知らない名前の**検査**と親の自動追加に効く。`uses` は**検査（知らない scope 名を止める）と案内文だけに使う印**で、開く scope・guide の絞りには効かない（絞りを止めたため）。**`engine`（版の下限）の欄は今は入れない**（人の決定。別に配る時に足す）。`uses` に使い道が無くなったら消す。
- `uses` に書ける名前は S0 の scope 一覧（`core`・`3d`・`2d-pixel`・`web`・`tools`）だけ。talk は ui・audio-time を `core` にまとめたので `["core"]`（実質何も増えない）。テストに使う例は core 以外（novel の `2d-pixel`・`web`）で書く。
- 置き場は **`plugins/*/plugin.json` が 1 つの元**。scope-guide S0 が scopes.json に持つ `plugins` 配列には**写さない**（二重管理を避ける）。
- **つなぐ段（T2a）**: go の `plugin` loader が `plugins/*/plugin.json` を全部読み、`name`・`uses`・`requires` を S0 の `PluginDecl` へ詰めて S0 の `CheckPlugins` とへ渡す（開く scope の計算は検査のためだけ）。`summary`・`code`・`engine` は loader だけが持つ（S0 は読まない）。知らない scope 名・循環・知らない `requires` はそこで止まる。T0 のうちは、S0 の単体テストに talk・novel の 2 件を**合成の宣言**で通す（ファイルが無くても動く）。
- 部品どうしの命令（`Cmd` の値）は使わない。novel→talk は関数の呼び出しで足りる（novel-tape-plugins §8 の送りのまま）。

## 3. 呼ぶ向きの検査と逆向き
- 検査: layers と同じ数え方（refs.tsv から（する側, される側）の組）。許す: 子→親・Plugin→engine。止める: engine→Plugin・親→子・兄弟。Plugin が 0 個の間は何も止まらないので、**今日から効く物は plannedOrigin の凍結**（scope-guide §2.4 ③と共用）。
- **plannedOrigin の足し（先にやってよい・scopes.json の 1 か所）**: S0 の `plannedOrigin.talk.mods` は Yarn・YarnRunner・YarnCommands・YarnCommands.Param・YarnStorage の 5 本。ここへ **RichText・UiDialog・UiTypewriter の 3 本を足す**（plugins/talk へ出す物がすべて凍結の内に入る）。足すと「engine→talk 候補の参照」は今の 1 件のまま（UiDialog→RichText・UiTypewriter→UiDialog は 3 本の内側どうしで、逆向きでない）。
- 逆向きは **1 件だけ**: `Flow.vocabJson`（Flow.flix:213 付近の `quote`）→ `Yarn.escape`。**直し方は、Flow の中に非 pub の 3 行の escape を置く**（`Yarn.escape` と同じ字を返す。字もキーの順も変わらない）。**engine の pub は 0**。`Json` の値で組む案は採らない（キーの順と字が変わり、7 テンプレートの `e2e/vocab.json`（コミット済み）の golden が割れる）。vocab.json の読み手は **`go/internal/flow`**（`go/internal/yarn` でない）で、直す前にその golden と escape の同じ規則をテストで固定する。JsonCodec には逃がす口が無い（旧の置き場 `src/engine_world/JsonCodec.flix` の 18 宣言・今の置き場 `engine/src/core/JsonCodec.flix` への移しは索引の後）ので、そこへは足さない。
- **T3 の後**: scopes.json の plannedOrigin `talk` を消し、origins に `plugins/talk → plugin:talk` を足す。frozenRefs は 0。Tape の `Dialogue` の口を直す時に YarnRunner の型を受けると engine→talk の 2 件目になる（凍結が止める）ので、novel-tape-plugins の S1 の依頼に 1 行足す。
- **`copy` の Plugin（novel）の検査**: 親→子・兄弟は、写した先（ゲーム・bench）に置かれた物で、engine の索引（engine の src・test だけ）には出ない。**写した Plugin の検査は bench 側の索引で流す**（`Plugin.Novel.*` → `Plugin.Rpg.*` を Mod の頭で数える。T2b の bench で）。engine 側で止まるのは engine→Plugin（凍結）だけ。

## 4. 照合表の「要」7 行: 今ある口で足りるか
前提: 合成は**骨組みの中**（生成ファイル `Plugins.flix`）でやる（row-contract §6・skeleton §4.1）。Plugin は `App -> App` を掛けず、`draws`・`hud`・`step`・`audio`・`sustained`・`load`・`preload`・`docFiles` などの口に関数を渡すだけ。App の `with*` は束ねずに差し替える物なので、骨組みの生成ファイルが 1 回呼ぶ。**engine の pub は 0 の見込み**。足りないと分かった物だけ 1 つずつ根拠付きで人へ出す。下の「骨組みの口」は engine 拡張でなく、2D 骨組み（T2b）が持つ口で、7 口が増えるので人へ一覧で見せる。
| # | 機能 | 今ある engine の口（足りる見込み） | 骨組み（生成ファイル・Ctx）の口 | novel の中で自前 | 確かめ（S0・読むだけ） |
|---|---|---|---|---|---|
| 5 | メッセージ枠 NVL/ADV・頁 | `App.withHudView`・`SortingLayer`（画面全体の層はゲーム側・docs/z-bands.md） | `draws`・`hud`（骨組みが帯へ並べる）。全画面を替える時は骨組みの「画面モード」を `Ctx` に出し、Plugin の `view` を選ぶ | 枠・頁・文字送りの描き | NVL・ADV が z-bands の帯に収まるか |
| 8 | 払い・タップで選ぶ選択肢 | `App.withMouseButtons`・入力の型（Gesture は novel の中にある） | `Ctx` に入力の欄（row で読む欄だけ宣言）。「入力を食う」旗は戻す値の `consumed: Bool` | Gesture・Gate・Hint | 今の `Controls.flix` が engine の入力のどこを読むか |
| 9 | 環境音・音楽・効果音 | `App.withMixer`（骨組みが 1 回呼ぶ） | 生成ファイルが Plugin の**チャンネル宣言**を束ねて `withMixer` へ渡す。`audio`・`sustained` の口 | MixerDoc・SoundLength | novel の mixer 宣言が束ねる形に収まるか（B1a の読み） |
| 13 | 文字送り・オート・スキップ | `Clock.Pace`・`Run.Scaled(k)`・`Run.Paused`・`Clock.withSlow` が既にある | 倍率を戻す値（`Scaled(k)`）として step の戻りに足し、骨組みが 1 か所で掛ける | 送りの規則（WorldRead） | `Clock.advance` の倍率で足りるか |
| 16 | セーブ・ロード・クイック・オート | `SaveFormat`（`make`・`withMigration`・`withGameVersion` ほか 34 宣言）・`SaveManager`（`write`・`read`・`slotPath`）・`Persistence`（`save`・`load`） | 骨組みは Plugin の State を**名前付きの Format（`SaveFormat.make(name, version)`）**で 1 つずつ `SaveManager`・`Persistence` へ渡す。生成ファイルは Plugin ごとの Format とスロットの鍵を束ねるだけ。migrate は Plugin が `withMigration` で持つ | `Saves`・migrate（TestMigrate）・スロットの画面 | `Saves.flix` が SaveManager・Persistence のどれを呼ぶか |
| 17 | 確認のウィンドウ | `Run.Paused`・`App.withCloseRequest` | 骨組みの `Cmd`（命令は骨組みが持つ・row-contract）か画面 enum | 画面 enum の `Ask`（今の形） | `World.flix` の Screen・WorldMenu の作り |
| 21 | ブラウザ版の裏読み・タッチの払い | `App.withBackgroundLoad`・`withLoadGate`・`withLoadWait` | `load`（Fs.FileRead）と `preload` の一覧を生成ファイルが骨組みの道へ載せる | 読む物の宣言 | go/exportweb_touch_test・web-load-check-2d。novel を的に足すか |
- **「Plugin が withView を包む」「novel が withMixer を呼ぶ」は採らない**（Plugin が App を触る形。row-contract §7）。
- **mixer の束ね**: `AudioMixer.Mixer` は buses・routes・ducks・cooldowns・snapshots の list を持つ record。生成ファイルが list をつなげば pub 0 で束ねられる。**同じ bus 名・同じ prefix の重なりは `plugin check` が止める**（overrides の重なりと同じ扱い）。
- **hooks 0 の Plugin**: `code: engine` の talk は生成ファイルに何も足さない。生成器が hooks 0 の Plugin で Unit の欄を作らないことを、T2 のテスト（Plugin 0・1・2 個）に 1 行足す。
- 結論: 口の足し先は 2D 骨組みの生成ファイルと `Ctx`（骨組み側・T2b）。engine の pub は、今の口で足りないと確かめた物だけ（見込み 0）。
- **決まらないうちは novel の Plugin 化（T4）に入らない**。T4 の門は「5〜21 の全部が今ある口か骨組みの口で埋まる」。

## 5. 段と見積もり（templates-out の段 7・8 に沿う）
**全段の門（共通）**: engine の拡張が要る Plugin は、作る前に人へ相談する。

| 段 | 中身 | java | 門 | 見込み |
|---|---|---|---|---|
| T0（今すぐ・java なし・済んだ分は notes） | 本計画のレビュー・§4 の確かめ（refactor の search・show・outline `--cached` だけ）・plugin.json の型の下書き・S0 の単体テストに talk・novel の合成宣言を足す設計・plannedOrigin の 3 本の足しの下書き | なし | 人の確認 | 3 h |
| T1 | Flow の中に非 pub の 3 行の escape を置いて `Yarn.escape` への参照を消す（vocab.json の golden を先に・読み手は go/internal/flow・engine の pub 0）。plannedOrigin に 3 本足す | 要 | test-engine_world・check・Go の yarn のテスト・`bin/fge scope check` | 1 h |
| T2 = 段 7 | 3D 骨組みの受け口（`plugins/`・`bin/fge plugin list/add/check`・生成ファイル・plugin.json・§3 の検査）＋ **T2a**: `plugins/*/plugin.json` を S0 の `PluginDecl` へつなぐ loader | 要＋go | plugin-check・bench/starter3d_plugins | 11〜13 h（templates-out の見積。**T3 の前に要るのは T2a と差し込み口だけ**で、この段の残りは待たない）＋ T2a 1 h ＋ **差し込み口（guide の案内・AGENTS 節・`plugin add`）1〜2 h** |
| **T2b** | **2D 骨組み（game-starter）の受け口**: §4 の骨組み側の口（`Ctx` の入力欄・画面モード・mixer 宣言の束ね・`load`/`preload`）と、生成器の 2D の口・`bench/starter2d_plugins`（骨組み＋全部の Plugin を写した物をコミットして字の一致を見る）。copy の Plugin の検査を bench の索引で流す（§3） | 要＋go | plugin-check（2D の bench）・web-load-check-2d・game-starter の new-game | **6〜10 h（推測・T2 の作りの流用）** |
| T3（**T2a と差し込み口の後**・段 7 の全部は待たない） | talk を `plugins/talk/` へ出す（**engine_world の上の layers の package**）（§1 の 7 Mod・Mod 名は変えない・`code: engine`・layers.json の置き場と役の説明・digest の置き場の列・テスト移動・guide・AGENTS 節・お題）。plannedOrigin を origin `plugin:talk` へ移し frozenRefs を 0 にする | 要 | check・test・layers の門・`bin/fge scope check`・new-game（2D・3D）・**game-starter 2D・3D の配る wasm が増えない（web-load-check・web-load-check-2d）**・agent-eval の go の測り | 8〜10 h（UiDialog 系 +1 h・索引の元・stage-engine.json・agents-pack・origins で +1 h。layers の承認待ちは含まない） |
| T4 | novel を `code: copy` の Plugin に（`requires: [talk]`）。§4 の 7 行。照合表 22 行＋付が全部緑。**付（テープ）は novel-tape-plugins の S5 の後**。見積は engine の pub が 0 なら下の幅の下側 | 要 | templates-out §4 の外す条件 ①〜④ | 35〜45 h（templates-out の推測の写し） |
| T5 = 段 8 | sound-novel-starter を別リポへ（templates は 2 本だけ） | 要 | release の門を全部 1 回 | 5〜6 h |
**合計（T0〜T5）: 約 70〜88 h**（T0 3＋T1 1＋T2a 1＋差し込み口 1〜2＋T3 8〜10＋T2b 6〜10＋T4 35〜45＋T5 5〜6＋段 7 の本体 11〜13 の一部）。templates-out の「Plugin 込み 97〜121 h・ノベル別 35〜45 h＋5〜6 h」と重なるのは **段 7（T2 の 11〜13 h）と T4・T5**で、二重に数えない。**templates-out に新しく足す分は約 20〜27 h**（T0 3＋T1 1＋T2a 1＋差し込み口 1〜2＋T3 8〜10＋T2b 6〜10 のうち段 7 に含まれない分）。
**順**: T0 は今の担当で進められる。T1 は java が要るので他の担当が空いてから。**T2a・差し込み口・T3 は templates-out の段 6b を待たない**（talk は `code: engine` で hooks が無く、受け口の 3D・2D の本体に依らない）。**段 7（T2 の本体）・T2b・T4・T5 は段 6b の後**（scope-guide の S0 の後でもある）。

## 6. やらない事
- rpg の Plugin 化（Journey・Calendar の行き先もその時）。
- 別 fpkg での配り・Plugin 間の命令（Cmd）・`deps` を型で守る形（novel-tape-plugins §8 の送りのまま）。
- scope の絞りに頼る事（止まっている。本計画は S0 の足場だけ使う）。
- Mod 名の変更・layers.json への例外・hd2d・retro3d・rpg-starter・tidepool の変更。
- engine の pub を相談なしに足す。App を Plugin が触る形（`withView` を包む・`withMixer` を呼ぶ）。

## 7. 人への問い
前の問いは人が答えた（`engine` の版の欄は今は入れない・guide の案内は出力の最後に 1 行）。**新しい問いは無い。**
- **人の指示（段の門）**: Plugin を作る時に engine の拡張（pub・口）が要る物は、**作る前に人へ相談する**。T1〜T5 の各段の門にこの 1 行を入れる（§4 の「足りないと分かった物」も同じ）。
