# plans/plugin.md 第 3 レビュー（2026-12-07・opus・読むだけ）

点数: **83 / 100**（80 点以上。下の「実装の前に直す」3 つは小さいが食い違いなので、人へ出す前に直すと良い）。
読んだ物: plugin.md 第 3 版・review1・review2・notes（人の決定 5 つ）・plugin-structure-1207.README・templates-out（§3 Plugin・§6・§7）・plugin-row-contract（§6・§7）・engine-skeleton-recipes §4・layer-split の頭・go/internal/scopes（main）・bin/lint-rules/scopes.json・go/internal/flow と go/internal/yarn の vocab の読み手・templates の e2e/vocab.json。
引いた物: `bin/fge refactor show|outline|search --cached` 約 26 回。refs は build/refactor/spans-resolved.refs.tsv を python で数えた。.flix に grep は打っていない。
注: 作業ツリーは別の担当の移し（src/engine_tools の削除・engine/src/core・engine_world/src への symlink）の途中で、`--cached` の「直したファイル」は 88〜580 と揺れた。宣言の在る無しは索引で確かめた。

## 1. review2 の必ず直す A・B・C と合計
| 指摘 | 判定 | 確かめた事 |
|---|---|---|
| A §0 の捨てた物と layers | **直った** | §0 に「engine_world の上の layers の package」（LAYER_PKGS・.layers・engine_full・stage-engine.json）を書き、T3 後は layers の門が止める、と書いた。捨てた物は「novel も同梱」1 点だけ |
| B 隠す仕様 | **直った** | 隠す仕様は消え、guide の行に Plugin 名と `plugin add` の案内。`uses`・`engine` の効き先を §2.2 に書いた |
| C 口の名前 | **直った**（T1 の案に新しい穴 → 2 の ②） | §4 の口は全部 `show --cached` で在る: App.withHudView・withMouseButtons・withMixer・withCloseRequest・withBackgroundLoad・withLoadGate・withLoadWait・Clock.Pace・Clock.withSlow・Clock.advance・SaveFormat.make・withMigration・withGameVersion・SaveManager.write・read・slotPath・Persistence.save・load・Tape.toJson・AudioMixer.Mixer。§1 の呼ぶ先も review2 の数えと同じ。refs で数え直し: talk 7 Mod の外の engine の src → 7 Mod は Flow→Yarn の **1 件だけ**（test は engine_world/test の 17 件で許す側） |
| 合計 | **半分** | 70〜88 h は足し算で出るが「段 7 の 11〜13 h の一部」が何 h か書かれず再現できない（全部足すと 71〜91 h）。templates-out に**新しく足す分**（T0＋T1＋T2a＋差し込み口＋T3＋T2b ＝ 約 20〜27 h）を 1 行で書くと二重数えの議論が要らなくなる |

## 2. 実装の前に直す（3 つ・食い違い）
① **§5 の末尾が人の決定 3 と食い違う**: 「T2 以降は … templates-out の段 6b の後」と書いたままで、T2a・差し込み口・T3 も段 6b の後（100 h 以上先）に読める。人の決定は「T2a と差し込み口だけ先に作ってから talk を出す」。→ 「T2a・差し込み口・T3 は段 6b を待たない（S0 は main にあり済み）。段 7 の残りと T2b・T4 は段 6b の後」と分けて書く。

② **T1 の「Json の値で組む」案は字が変わる**: `Flow.vocabJson` は「キーの順は固定」の手書きで、`Json.JObject` は Map なのでキーが名前順になり、字下げ・1 行 1 要素の形も変わる。e2e/vocab.json は **7 テンプレートにコミット済み**（hd2d・retro3d・rpg を含む＝直さない側）なので、「golden 1 本で固定」はバイトの golden なら必ず赤になる。また読み手は `go/internal/flow`（check.go の Vocab）で、`go/internal/yarn` ではない（yarn が読むのは assets/talk/vocab.json の別物）。→ どちらかに決めて書く:
   (a) **推し**: Flow の中に非 pub の 3 行（`\\`・`"`・改行の置き換え。今の Yarn.escape と同じ）を置き、`quote` だけ差し替える。字は 1 バイトも変わらず、engine の pub 0・テンプレートの vocab.json も触らない。WhyNot に「JsonCodec に逃がす口が無く、Json で組むとキーの順が変わるため」。
   (b) Json で組むなら、golden は「パースして等しい」で比べ、game-starter 2D・3D の vocab.json だけ作り直し、他のテンプレートは古い字のまま（Go はパースするので動く）と書く。
   T1 の門の「Go の yarn のテスト」は `go/internal/flow` のテストへ直す。

③ **`code: engine` の `plugin add` が何も変えない事が書かれていない**: talk は engine_full に常に入るので、`plugin add talk` を打たなくても Yarn は呼べる。guide の案内「入れる: bin/fge plugin add talk」は「入れないと使えない」と読める。→ engine 種類の add は「project.json に宣言を残す（novel の requires の検査と guide の『入れた』印のため）だけ」と §2.1 に書き、案内の字を「engine 同梱・そのまま使える（宣言: `bin/fge plugin add talk`）」の形にする。また T3 の前に作る `plugin add` は **engine 種類だけ**を受け、copy は段 7・T2b まで「まだ無い」で止める、と範囲を書く（段 7 の `plugin add` との二重作りを避ける）。

## 3. 人の決定 5 つの入り方
| 決定 | 判定 |
|---|---|
| 1 Plugin は 2 種類・talk は同梱で Mod 名そのまま・他は写す | 入った（§2.1） |
| 2 plugins/talk は engine_world の上の layers の package | 入った（§0・T3）。ただし今ツリーで層の移し（engine/src/core など）が進んでいるので、T3 は「その移しの main 入りと索引の作り直しの後」と前提に 1 行足すと良い |
| 3 T2a と差し込み口を先に | **§5 の表は入ったが §5 末尾が食い違う**（2 の ①） |
| 4 隠さない・行に案内 | 入った（§2.1）。案内の字は 2 の ③ |
| 5 refs を数える検査 | 入った（§3） |

## 4. 残りの漏れ（あれば良い）
1. T0 の「S0 の単体テストに talk・novel の合成宣言を足す設計」は、scopes_test.go に既にある（talk `core`・novel `requires talk`・`uses 3d`）。済みと書き、例を novel `2d-pixel`・`web` に合わせるかだけ残す。
2. §2.1 の根拠は skeleton §4.4 の fpkg の行だけに当てている。同じ表の「engine_world の Internal でない mod は engine の pub が増える」の行にも「talk は今ある pub を移すだけで増えない」と 1 行。
3. §2.1 末の「`Plugin.Novel.*` へ移る名前の扱いは T4 の入口で決める」は、表の「Mod は `Plugin.<Name>.*` の下」と食い違う（review2 の漏れ 3 が半分だけ）。「置き場は決まり・どの名前を残すかを T4 で」に直す。
4. AGENTS の節を plugins/talk の持ち物にした後も、agents-pack（sync-agents）が**入れた・入れないに関わらず**今と同じ節を差し込むことを T3 の中身に 1 行（決定 4 を作りの側で守る）。

## 5. 新しい問い 2 つの推し
- **問い 1（`engine` 版の欄を今入れるか）**: 推し「入れる」は**妥当でない**。`code: engine` は engine と同じ版で配られ、`copy` も `plugin add` がゲームの使う engine の束の `plugins/` から写すので、版が食い違う場面が今は無い。§2.2 自身が「使い道が無くなったら消す」と書いており、使い道の無い欄を先に足す形（YAGNI）。→ 推しを「**今は入れない**。外のリポの Plugin を受ける時に足す」に替える。S0 の PluginDecl も持たないので消して困る物は無い。
- **問い 2（guide の案内の置き方）**: 向き（AGENTS を膨らませず guide で 1 回）は妥当。だが「行の末尾 1 行」と「行を増やさず」が両立せず、talk の 7 行それぞれの末尾に付けるのか、`guide talk` の出力の最後に 1 行足すのかが読めない。→ 選択肢を「(a) 題ごとの出力の最後に 1 行（推し・7 行に繰り返さない）(b) 各行の末尾に付ける (c) AGENTS の節の見出しに 1 行」に分けて出す。(c) を退ける理由は「膨らむ」（1 行なので弱い）でなく「AGENTS は全ゲームに配られ、案内は guide で引いた時だけ要る」に替える。

## 6. 点数の内訳
A・B・C の直り（+）・決定 1・2・4・5 の反映（+）・§4 の口が全部実在（+）／§5 末尾の決定 3 との食い違い（−5）・T1 の字が変わる穴と Go の読み手の誤り（−5）・engine 種類の add の意味の抜け（−4）・合計の再現性（−2）・問い 1 の推し（−1）。
