# plans/plugin.md 第 2 レビュー（2026-12-07・opus・読むだけ）

点数: **77 / 100**（80 点未満。下の「必ず直す」3 つを直せば 80 点台に届く見込み）。
読んだ物: plugin.md 第 2 版・review1・notes・plugin-structure-1207.README・templates-out（§1・§3 Plugin・§4・§6・§7）・novel-tape-plugins（§8・GO・§3 の確定）・plugin-row-contract（§2 R'-ctx・§6・§7）・engine-skeleton-recipes §4・scope-guide.notes の末尾（人の決定）・go/internal/scopes（main）・bin/lint-rules/scopes.json。
引いた物: `bin/fge refactor search|show|outline --cached` 約 30 回。refs・decl は build/refactor/*.tsv を python で数えた。.flix に grep は打っていない。

## 1. 必ず直す 5 点（review1）は直ったか
| 指摘 | 判定 | 確かめた事 |
|---|---|---|
| M1 問い 1 と捨てた案の食い違い | **半分** | `code: engine｜copy` の仕様と根拠は入った。だが §0 の「捨てた物」に**「`plugins/talk` を layers の層にして `.layers` で束ねる案」が残ったまま**で、§2.1（engine_full の木へ集める）・notes §4.3（LAYER_PKGS・.layers・stage-engine.json に `plugins/talk` を足す）・T3（layers.json の置き場）はまさにその案を採っている。→ 必ず直す A |
| M2 UiDialog・UiTypewriter も talk へ | **直った** | refs.tsv で数え直し: talk 7 Mod の外の engine の src から 7 Mod への参照は `Flow → Yarn.escape`（Flow.flix:215）の **1 件だけ**。RichText ← UiDialog・Yarn、UiTypewriter ← UiDialog、UiDialog ← 0。plannedOrigin に 3 本足しても frozenRefs 1 のまま（CheckPlanned は束の内どうしを数えない）。Tape（novel-tape の pub）も Yarn 系を参照していない |
| M3 §4 を「今ある口」の表に | **おおむね**（名前の誤り 2 か所） | show/search で在ることを確かめた: `App.withHudView`・`withMouseButtons`・`withMixer`・`withAudio`・`withSustained`・`withCloseRequest`・`withBackgroundLoad`・`withLoadGate`・`withLoadWait`・`addOutput`・`Clock.Pace`・`Clock.withSlow`・`Clock.Run.Scaled`・`Clock.Run.Paused`。**無い物**: #16 の `Save`・`SaveKey`（search 0 件。在るのは `SaveFormat`・`SaveManager`・`Persistence`）。`SortingLayer` は engine に無くゲーム側（本文の注どおり）。→ 必ず直す C |
| M4 2D の受け口 | **直った** | T2b（6〜10 h・推測）が段にある |
| M5 宣言例と PluginDecl | **直った** | S0 の `Scopes` は core・3d・2d-pixel・web・tools で、`["core"]`・`["2d-pixel","web"]` は `CheckPlugins` を通る。T2a で loader が `Manifest.Plugins` を詰める形も S0 の型（name・uses・requires）と合う |

## 2. 必ず直す（3 つ）

### A. §0 の「捨てた物」と本文の食い違い（M1 の残り）＋ layers の扱いを書く
- `code: engine` の talk は、実体として「`plugins/talk` を layers の 1 package にして engine_full へ束ねる」形。§0 の捨てた物から 2 つ目を消し、「talk は engine_world の上の layers の package（`plugins/talk`）になる。下の層から talk を呼べないので、T3 の後は engine→talk を止めるのは layers の門（凍結 0）」と書く。
- これは layers.json の package を 1 つ足す変更なので、人の決め「plan→gl は計画とレビューと人の承認」に当たる。§7 の問いに出す（下の問い 5）。
- 付随: refactor の索引の元（`plugins/talk/src` を索引に入れる）・stage-engine.json（配る束へ plugin.json を入れる）・agents-pack を T3 の中身に書く。T3 後は scopes.json の plannedOrigin `talk` を消し、origins に `plugins/talk → plugin:talk` を足す、まで書く。

### B. 「入れていないゲームでは talk の guide・AGENTS の節が出ない」は、人が止めた絞りに当たる（新しい食い違い）
- scope-guide.notes の人の決定: 「scope の絞りは止める・guide は Mod ごとのまとめと legacy の沈めだけ」「テンプレの topics は変えない（AGENTS.md の節の絞りとして別に要るなら改めて相談）」。§2.1 の「入れていない Plugin の guide・AGENTS の節を出さない」は、Plugin の有無で guide の行と AGENTS の節を絞る新しい仕組みで、game-starter 2D・3D（今は topics all で talk・novel の節が入る）の AGENTS.md を減らす。**仕様として書かず、人への問いに出す**（下の問い 4）。
- 併せて、絞りを止めたので `scopes.Open`・`IsOpen` は guide から呼ばれない。`plugin add` の「開く scope を計算する」と `uses` の欄は**何にも効かない**。`uses` を「検査だけの印」と書くか、plugin.json から外す（YAGNI）。`"engine": ""` の欄も意味が書かれていない（engine の版の下限なら書く・要らなければ消す）。

### C. §1・§4 の「今ある口」の名前を実物に合わせる
- §4 #16: `Save`・`SaveKey` → 実在の `SaveFormat`（`SaveMigration` ほか 34 宣言）・`SaveManager`・`Persistence`。どれで骨組みのセーブを束ねるかを書き直す。
- §1 の「talk は Doc・Save・Timeline・UiLayout などを呼ぶ」→ refs の実物は **Color・FontAtlas・Render・TextDraw・Vec2（RichText）／UiStore（UiDialog）／Num（UiTypewriter）／DocJson・Fs・JsonCodec（Yarn）／Curve・Suggest・JsonCodec（YarnCommands・YarnStorage）／Clock（YarnRunner）**。Internal は 0。YarnStorage は Save を呼ばない（JsonCodec と Suggest だけ）。
- §3・T1 の JsonCodec: 「`--cached` では引けない」は半分だけ正しい。索引には JsonCodec が**旧の置き場 `src/engine_world/JsonCodec.flix`** で 18 宣言（expect*・encode/decode*・*Or・floatToBd・intToBd）入っていて、**文字列を逃がす口は無い**（今の置き場 `engine/src/core/JsonCodec.flix` への移しは索引の後）。代わりの案: `Tape.toJson` と同じく Flow.vocabJson を `Json` の値で組んで書き出せば、engine の pub は 0 で済む見込み。T1 の推しをこちらにし、「口を足す相談」は Json で組めなかった時だけにする。

## 3. 残りの漏れ（あれば良い）
1. **mixer の束ね**: `AudioMixer.Mixer` は buses・routes・ducks・cooldowns・snapshots の list を持つ record。生成ファイルが list をつなげば pub 0 で束ねられるが、**同じ bus 名・同じ prefix の重なり**の規則が無い。`plugin check` で止める（overrides と同じ扱い）と書く。
2. **talk の hooks**: `code: engine` の talk は Plugins.flix に何も足さない（hooks 0）。生成器が hooks 0 の Plugin で Unit の欄を作らないことを T2 のテスト（0・1・2 個）に 1 行。
3. **novel の名前**: review1 のあれば良い 5 のまま。写す Mod は Flix の決まりで `Plugin.Novel.*` の下しか置けないので「T4 の入口で決める」は「決まっている」に直せる。
4. **Tape との順**: novel-tape の Tape（engine_world の pub）は今は Yarn 系を呼ばない。Dialogue の口を直す時に YarnRunner の型を受けると engine→talk の 2 件目になる。plannedOrigin の凍結が止めるので、novel-tape 側の S1 の依頼に 1 行足す。
5. **問い 2 の前提**: talk は `code: engine` で hooks が無いので、T3 に要るのは段 7 の全部ではなく **T2a（plugin.json の loader）と guide・AGENTS の差し込み口**だけ。段 7（3D の受け口・11〜13 h）は templates-out 段 6b の後なので、T3 を段 7 の後へ置くと talk の移しが 100 h 以上先になる。順の選択肢を問い 2 に出すと良い。

## 4. 段と見積
- T0 3 h・T1 1.5 h は妥当（C の Json で組む案なら T1 は 1 h 前後）。T2a 1 h は loader と単体テストだけなら妥当。
- T3 7〜9 h: A の付随（索引の元・stage-engine.json・agents-pack・origins）で +1 h を見込む。layers の承認待ちは時間に入れない。
- T2b 6〜10 h は推測のまま可。mixer の重なりの検査（漏れ 1）を足す。
- **合計が無い**: T0〜T5 で約 70〜88 h（T4 35〜45 h が大半）。templates-out の「Plugin 込み 97〜121 h・ノベル別 35〜45 h＋5〜6 h」とどこが重なるか（T2 = 段 7 の 11〜13 h は二重に数えない）を 1 行書く。

## 5. 問いの見立て（人へ出す形）
- **問い 1**（`code: engine｜copy` の 2 種類）: 推し妥当。そのまま出せる。
- **問い 2**（受け口の前に talk を出すか）: 推しの向き（段 7 の全部より前には出さない）は妥当だが、選択肢を「(a) 段 7 の後 (b) T2a＋差し込み口だけ先に作り、その後に T3 (c) 今すぐ」にすると選べる。推しは (b)（漏れ 5）。
- **問い 3**（検査で守る）: 推し妥当。A のとおり T3 の後は layers の門が engine→talk を止める、と理由を足す。
- **新しい問い 4**（B）: 入れていないゲームで talk・novel の guide の行と AGENTS の節を隠すか。選択肢 (a) 隠す（本文の今の仕様）(b) 隠さず、guide の行に Plugin 名と `plugin add <名前>` の案内を付ける (c) 今は決めず、AGENTS の節の大きさを測ってから。推し **(b)**: 絞りの測りが no-go・人が topics を変えないと決めた・skeleton §4.3「guide の行から部品の名前へつなぐ」と合う。
- **新しい問い 5**（A）: `plugins/talk` を engine_world の上の layers の package として足すか。選択肢 (a) 足す（layers.json に package 1 つ・Mod 名そのまま）(b) src は engine_world に置いたまま、plugin.json だけ `plugins/talk` に置く (c) 別 fpkg。推し **(a)**: 人の決め「置き場は plugins/」と合い、layers の門が逆向きを止める。(b) は置き場の決めと合わない・(c) は mount の制約で不可（notes）。
