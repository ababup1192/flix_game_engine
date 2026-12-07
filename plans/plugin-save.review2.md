# plugin-save 計画 第 2 版 レビュー 2（2026-12-07・opus・読むだけ）

**点数: 80 / 100**（review1 は 70 点。実装へ進んでよい線にぎりぎり届く。下の「必ず直す」3 点は S1 の依頼文を書く前に計画へ入れる）

照らした物: plans/plugin-save.md 第 2 版・review1・docs/save-compat.md（決まり 5・6）・docs/api-digest（SaveFormat・App.Output）・
templates/game-starter/{lint/rules.flix,src/Main.flix,src/Game.flix}・bin/lint-rules/{record-wrap,state-shape}.json・engine/test/TestContentCache.flix（差し替え handler の前例）・
agents-pack/guide/test-flow.md と plugin.md（main と、スパイクの worktree agent-a9cf9cc8220f86d89 の両方）・コミット 0fb9f6e8f。
java・go・make・flix は回していない。.flix は Read と、TestContentCache.flix の handler の行を見る grep 1 回。

## 1. review1 の 6 点

| 指摘 | 判定 | 残り |
|---|---|---|
| M1 未来の版の上書き | 直った（Block の間は `keyOf` が `""` のまま・`load` は FileRead だけ） | Keep を `request` で使い切る形に穴（下の R1） |
| M2 pub の数・pub-no-caller | 直った（案 A は def 9・案 B は def 14。全部テストの表がある・`write` は非 pub） | handler の書き方の注意（§3） |
| M3 `list` の重なり・道 | 直った（`list` を消した・`SaveManager.slotPath`・`Codec` は `Format` を受ける） | なし |
| M4 `lastRequested` | 直った | なし |
| M5 書く量・読む場所 | ほぼ直った（7 項目を正直に出し、`Controls.loadDocs` → Res に決めた） | World へ渡す所が書けていない（R4） |
| M6 測り方 | 前提は直った（お題 A 全部・S1 の中・同じ worktree の版） | 何本流すかと判定の決めが無い・測る版の guide が Plugin を指さない（R2・R3） |

## 2. Keep／Block の門は決まり 5・6 を満たすか

**決まり 6（未来の版を上書きしない）: 満たす。** `load` が `Refused` を見たら `pending` は `Block` で始まり、`request` は何も変えず、`keyOf` は `""` のまま → `addOutput` は一度も `write` を呼ばない。起動のたびに `load` し直すので、新しく始めても前のセーブは残る。テスト 9 と S3 ③ で確かめる形もある。

**決まり 5（控えは 1 回だけ・書き換えの前に残す）: 普通の遊びでは満たすが、2 つ穴がある。**

- **R1-a 控えが書かれずに消える道がある。** 今案は「最初の `request` が Keep を使い切り、門を Open へ戻す」。ところが `request` と `write` は 1 対 1 ではない:
  `onJump = Skip` の拍（START・F8 の巻き戻しからの再開など）で鍵が変わると、出力は書かずに鍵だけ進む。同じ拍の中で `request` が 2 回呼ばれれば 1 回目の頼みは書かれない。
  この時、控えを抱えた 1 回目の頼みが書かれずに捨てられ、次の `request` は門が Open なので**控え無しで本体を上書きする**。
  直し: **Keep を `request` で消さず、起動の間ずっと持つ。`write` は Keep の間、毎回「控え → 本体」の順に書く**（控えの中身は起動時に読んだ字で毎回同じなので、何度書いても結果は同じ）。テスト 8 の「2 回目は控えを書かない」は「2 回目も同じ字を控えへ書く」に変える。
- **R1-b 「同じ版の控えが既にあれば写さない」を見ていない。** 第 2 版は「起動のたびに版が今の版になるので要らない」とするが、人が古い版のファイルを手で戻した時・前に一度上げてから下げた時は、既にある `.v1.bak` を別の字で上書きする。
  `load` は `Fs.FileRead` を持つので、**`load` で控えの道も読み、既にあれば門を Open にする**だけで決まり 5 の文どおりになる（`write` に FileRead は要らないまま）。
- **R1-c 壊れた字（`.broken`）**: 控えてから上書きは推しどおりで良い。道を `<道>.broken` 1 つに決めると、2 回目に壊れた時に前の `.broken` を上書きする。R1-b と同じく「既にあれば Open」にするか、上書きしてよいと WhyNot に 1 行書くか、どちらかを決める（推し: 前者。仕組みが R1-b と同じ）。
- `decodeText` の Err には「書き換えの抜け」（ゲームの作り誤り）も入り、`Broken` として控え＋上書きになる。控えが残るので遊ぶ人は救えるが、テスト（決まり 4 の見本）が先に止める物なので、そう 1 行書いておく。

## 3. pub が全部呼ばれて pub-no-caller に当たらないか

- game-starter の `pubNoCaller` は「定義元の mod の外（src/ と test/）から 1 度も呼ばれない pub な **def**」を止める。型（`Codec`・`Loaded`・`Opened`・`Pending`）は見ない。テストの mod `TestPluginSave` は `Plugin.Save` の外なので、テストからの呼びで足りる。
- 案 A の 9 本（`make`・`textOf`・`parse`・`load`・`none`・`request`・`lastRequested`・`isBlocked`・`output`）、案 B の +5 本（`encode*`）は、§3 の表のとおり全部テストが呼ぶ → **写した直後から pub-no-caller は緑**。`write`・`gateOf`・`readText` は非 pub で良い。
- テストの門（test-calc・test-branch）への注意を依頼文に足す:
  - 差し替え handler は `if`・`match` で道を分けない（test-branch は test/ の def の中の分岐を全部止める。handler の中の def も test/ にある）。**`Map[String, String]` を引く形**（TestContentCache.flix の `def read(path, k) = k(Option.toOk(missing(path), lookup(path)))`）にそろえる。
  - 書かれた物を受ける handler は `Ref` に足すだけにし、比べる側で List の加工をしない（test-calc）。比べるのは「`Map` に入った道 → 字」を直の値で。
  - Flix の handler は効果の操作を全部書く要がある。`Fs.FileRead`（read・readLines・readBytes）と `Fs.FileWrite` の操作の一覧は S1 の先頭で `bin/fge api` で確かめる（§7 に既にある）。
  - テスト 7 は 4 つの結果を 4 つのテストに分ける（1 テスト 1 アサート）。
- 1 つ見直す所（R5）: `request(slot, value, pending)` が slot を取るが、門（Keep・Block）は `load(codec, slot)` で読んだ 1 枠の物。別の slot を頼むと、1 枠目の Block で 2 枠目まで止まり、1 枠目の控えを 2 枠目の書きで書く。v1 は 1 枠なので、**slot は `load` と `none(slot)` で 1 度だけ決めて `Pending` が持ち、`request(value, pending)` にする**（pub の数は変わらない）。

## 4. Res に `Opened` を持たせる形は lint に当たるか

- **record-wrap: 当たらない。** 根は `World.World` だけ（record-wrap.json の `roots`）。Res は見ない。World の `pending` は enum の `Pending` で、型の展開はそこで止まる。world-resource の `resourceTypes`（`.Doc$`・`Doc.(Spec|Rec)$`・アトラス・Mixer・Yarn）にも当たらない。world-fields は World の欄が 1 つ増えるだけ。
- **state-shape: 当たらない**（`Loaded` の 4 case は名指しの `stateEnums` ではなく、Bool の欄も足さない）。
- **層（rule-to-view）: 当たらない**。`load` を呼ぶのは Controls（入力の境目）、`Plugin.Save` は規則の側で View も Controls も呼ばない。
- **R4 ただし World への渡し方が書けていない。** game-starter の `World.initial()` は引数を取らず、`Game.app(loaded)` の中で `Resources.of(loaded, World.initial())` と組む。
  §2.4 の「World.initial: pending = opened#pending」は World.initial の引数を変えることになり、テスト・Starts・E2e の呼び手が全部変わる。
  → 写経元を **`Resources.of(loaded, World.initial() |> World.withSave(Res.saveOf(loaded)))`（Game.app の本文だけ変え、引数は変えない）** に直す。Res の `Opened` を読む口の名前もゲーム側の例に出す。
- あわせて、同じ起動の中で宿に泊まってからタイトルへ戻った時の「つづきから」は、Res の `state`（起動時の物）では古い。`lastRequested(w#pending)` が Some なら出す、を 1 行書く。
- `Pending` が Keep の間は起動時に読んだ字を持つ。World が `ToString`（flow の `expect world=`・世界の要約）に出ると、セーブの字がそのまま要約に載る。`Pending` は `ToString` を自前で書き、rev と門の名前だけを出す（§7 の `Eq` の項に足す）。

## 5. 測り方は 2 本以上で判定できる形か

**まだ判定できない形。**
- **R3-a 本数と決めが無い。** §6 は Plugin 入りの担当を何本流すかを書いていない。比べる相手は C1・C2 の 2 本なので、**Plugin 入りも 2 本（D1・D2）**にし、決めを先に書く: 「2 本とも `plugin add save` を採り、決まり 5・6 を満たす → 採用」「1 本 → summary と guide の行を直してもう 1 本」「0 本 → 入口を見直す」。参考の指標（見に行った回・行数）は 2 本の平均と C1・C2 の平均を並べるだけで、差で採否を決めない。
- **R3-b 決まり 5・6 の確かめを実機のスクリプトでやるのは重い。** 宿まで歩いて保存するには窓で遊ぶ要があり、flow では出力が流れない（`addOutput` は Main だけ・跳んだ拍は Skip）。
  → 比べる相手（C1・C2・B）は**コードを読んで判定**する（版を比べて書かない所・控えを書く所があるか。C2 は無い）。Plugin を採った D1・D2 は「`src/Plugin/Save.flix` が元のバイトのまま」＋「Main の `addOutput` が `Plugin.Save.output` を通す」で満たすと見なし、仕組み自体は S3 の 3 つの確かめで 1 回だけ実機で見る。
- **R2 測る版の guide が Plugin を指さない（主の指標を潰す）。** 測る worktree（0fb9f6e8f）の `agents-pack/guide/test-flow.md` は、`guide セーブ` で `SaveManager.write`・`Persistence.save`・`SaveFormat.saveValue` の 3 行を返す（main も「`SaveFormat.load` / `save`（未来の版は上書きしない）」の行がある。`save` は `addOutput` から呼べないので、この行はそもそも誤った道を指している）。
  plugins/save を足すだけだと、担当は `guide セーブ` でこの行に当たり、Plugin を見ずに自前に倒れる（C1・C2 と同じ）。
  → S4 に「test-flow.md のセーブの行を `bin/fge plugin add save` へ向け直す（`SaveFormat` の行は見本と版の上げ方だけ残す）」を入れ、**測る版は「plugins/save＋この guide の直し」を 1 つの差として入れる**。§6 の「plugins/save だけを足した版」を書き直す。plugin.md の keywords に「セーブ・save」を足すのも同じ差に入れる。

## 6. 直すと良い（任意）

- §2.5 の「測る版は案 B」は良い。案 A を人が採った時は Plugin の `encode*` が消えるので、写したゲームの呼びを `JsonCodec.encode*` へ置き換える手順を README に 1 行。
- §8 の問 4（壊れた字を控える）は R1-c で決まるので問いから外せる。問 5（guide）は R2 で「行の向け直しまで要る」に答えが出るので外せる。

## 7. 必ず直す（上位 3）

1. **R1 Keep を起動の間ずっと持ち、`write` は毎回「控え → 本体」。`load` で控えの道を読み、既にあれば Open。** テスト 8 を直す。あわせて R5（slot を `Pending` に持たせる）。
2. **R2＋R3 測る版を「plugins/save＋guide の test-flow.md の行の向け直し」にし、Plugin 入りを 2 本流して、採否の決めを先に書く。** 決まり 5・6 は比べる相手をコードで判定する。
3. **R4 写経元を `Game.app` の本文で `World.initial() |> World.withSave(…)` にし、引数を変えない形へ。** 「つづきから」の出し分けに `lastRequested` を入れ、`Pending` の `ToString` を自前で書く。

## 8. 人へ聞く点（3 つで足りるか）

第 2 版の §8 の 1〜3 は残す。4・5 は上のとおり計画の中で決まるので外してよい。**1 つ足す**:
- 4（新）. 測りで Plugin 入りの担当を **2 本**流してよいか（java が 1 本ずつ・時間が倍。1 本だと採否が偶然か分からない）。

→ 人へ聞くのは 4 つ（JsonCodec の 5 本・道を slotPath に揃える・測る worktree・2 本流す）。guide の向け直しは engine の文書の直しで、計画の中で決めてよい。
