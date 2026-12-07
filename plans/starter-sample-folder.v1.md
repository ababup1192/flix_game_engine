# game-starter の見本を 1 フォルダに集める（計画 第 1 版・2026-12-04）

人の決めた路線: 「見本を 1 フォルダ（`src/sample/`）に集め、骨組みは見本を知らない形にし、つなぎは 1 行（に近い所）だけ。片付けは『フォルダを消す＋つなぎを替える』」。
前の計画 plans/starter-trim.md（a+ = 手順の節・案内・実在の検査）は「手順を書く」計画で、これは「構造で手数を消す」計画。調べの記録は plans/starter-sample-folder.notes.md。

## 1. 目的と合格線
- 見本（歩く主人公・KeysDoc・SampleDoc・それを確かめるテストと flow）を `src/sample/` に集める。骨組み（World・Res・Controls・View・Starts・E2e・DocSchemas）は見本の名前を 1 か所（つなぎのファイル）を除いて引かない。
- 合格線:
  1. `fge new` の後、見本を外す手が **3 手以内**（`rm -r src/sample`・つなぎの差し替え・project.json の 2 欄）。AI が読む手順は AGENTS.local.md の 6 行。**コンパイルエラーの直しは 0 回**。
  2. 見本なしの骨組みだけで `check → test → lint → render` が通る（門で守る・§5）。
  3. 見本ありの絵は 1 画素も変わらない（`make render-all` の差が 0。出たら入れる前に止めて報告）。
- 目標から外すもの: 「片付けが 2 手」。project.json の `editor.resources` は JSON で条件を書けず、Studio（凍結中）を触らない限り見本の 2 欄が残る（§3 の 3 つ目の手）。

## 2. 今の依存（starter-trim §1 を今のコードで確かめ直した。差分は太字）
骨組み → 見本（約 25 か所・9 ファイル）:
| 骨組みの所 | 見本を引く中身 |
|---|---|
| World | `Screen.Play(Session)`・`SessionRec`・`initial`・`heroBox`・`heroAt`・`placeHero`・`moveHero`（`SampleDoc.speed`）・`step`・`Input` |
| Res | `Docs`・`Res` の欄 sample・keys・`build`・`withSample`・`withKeys`・`shadeRamp`（'a' 1 色。見本の絵のための物） |
| Controls | `inputOf`（KeysDoc）・`step`・`loadDocs`・`reloadSample`・`reloadKeys`・`docTable` の 2 行 |
| View | `In.hero`・`In.heroBox`・`halo`・`hero`・`heroSpriteAt`・`layers` の積み・`inputOf`。**`quitPrompt` は SampleDoc の欄を読む（骨組みの機能が見本の Doc に同居）** |
| Starts・E2e | `at`・`coordOf`・probe の x・y・指紋 `hero=` |
| DocSchemas・project.json | sample の 1 行・editor.resources の sample・keys |
| 見本 → 見本 | KeysDoc・SampleDoc・assets 4 本（player.keys.json・keys.schema.json・sample.kind.json・sample.schema.json）・`e2e/walk.flow`・テスト（TestStarts 全部・TestDocs の sample・keys 5 本・TestRules の主人公 4 本） |

**骨組みの機能で見本に紛れている物**: 終了の確認（`World.Quit`・`Press`・`askQuit`・`View.quitPrompt`・テスト 5 本）。これは骨組みに残す。`SampleDoc.quitPrompt` だけが見本の Doc に載っている。
**制約が 3 つある**:
- Flix の record の欄・match の case は条件で消せない。見本の型が出る所を 1 か所に束ねない限り、片付けは骨組みの各所の編集になる。
- Res は World を使わない・ファイルどうしは輪を作らない（lint の module-cycle。型の参照も数える）。見本が World・Res を引くと輪になるので、見本は World でなく「見本の状態」だけを受ける形にする。
- flow は `e2e/*.flow` だけを引く（go/internal/flow/run.go:70・サブフォルダは引かない）。見本の問い（x・y）を使う walk.flow が残ると flow check が落ちる。

## 3. 案の比べ
### 3.1 「1 行で差し込む」形（Flix）
骨組みが見本について知るのは「状態の型・描く元の型・Doc の束の型・見本の口の束」だけにする。口の束は record（`Part`）にして、骨組みは `Slot.part()` を呼ぶ。

| 形 | 中身 | 片付けでのつなぎの手 | Flix の危うさ | 骨組みの読みやすさ |
|---|---|---|---|---|
| **A 型の別名 4 本＋口の record（おすすめ）** | `src/Part.flix`（骨組み・見本を知らない）が `Shared`（共有の読み取り値 = sprites・theme）と `Part[s, d, r, l]` の record（initial・load・build・reload の行・step・look・draw・starts・probes・brief・docFiles）と、見本なしの `Part.none()`（全部 Unit）を持つ。`src/Slot.flix`（つなぎ）が `State`・`Docs`・`Res`・`Look` の別名 4 本と `part()` を持ち、見本ありは `Sample.*` を指す | Slot.flix の 5 行を、すぐ下にコメントで置いた見本なしの 5 行と入れ替える（1 回の Edit） | 低い。record に関数を入れるだけ。型の別名は enum で包む既存の流儀（SampleDoc の `enum Doc(Rec)`）と同じ。効果つきの関数（`\ Fs.FileRead`）を record の欄の型に書く所だけ小さな試しが要る | 骨組みが `Slot.State` の名前で読める。見本が付く所は 1 ファイルに集まる |
| B trait＋連想型 | `trait Part[s]` に `type Res`・`type Docs` を持たせ、見本が `instance Part[Sample.State]`、骨組みは `Part[Unit]` を既定で持つ。つなぎは別名 `Slot.State` の 1 行 | **1 行**（`Sample.State` → `Unit`） | 中〜高。連想型・trait は engine の flix では使い込みが少なく、`Expected X, Got X` や codegen の回帰（memory: feedback_flix_inference_limit・match の _ の codegen）に当たる恐れ。試してから決める | 1 つの別名で全部切り替わるのが綺麗 |
| C 骨組みに 1 行ずつ直書き（`// sample` の印行） | 25 か所に 1 行ずつ。消すのは印行を `sed` で | 25 行 | 低い | **消すと成り立たない**（record の欄・match の case・`::` の連なりは行を消すだけで壊れる）。却下 |
| D effect | 見本が `eff Sample`、骨組みはハンドラを `run with` | 差し替え 1〜2 行 | 中。状態の型が骨組みに要るので型は束ねられず、見本を状態なしに限る | 状態を持たない見本ならきれい。主人公は位置を持つので合わない。却下 |
| E Option の欄（`sample: Option[SampleState]`） | 見本の型を骨組みが知る | 型が骨組みに残るので消せない | 低い | 却下（片付けにならない） |

**おすすめは A**。B は 30 分のスパイクで通れば、A の Slot.flix の 5 行を trait の 1 行に畳める（A から B への移りは Slot.flix と Part.flix だけで、骨組みの他のファイルは変わらない）。
A の骨組みの側の形（見本が入る所）:
- World: `Screen.Play(Slot.State)`。`initial` は `Slot.part()#initial`・`step` は `Slot.part()#step` に任せる。主人公の関数（`heroBox`・`heroAt`・`placeHero`・`moveHero`）は World から `Sample`（見本）へ移る。**World の欄は増やさない**（AGENTS.local.md の「場面の値は payload へ」の決めと同じ向き）。
- Res: `Docs`・`Res` に `part = Slot.Docs / Slot.Res` の 1 欄ずつ。`withSample`・`withKeys` は消え、reload は部品が返す行で替える。
- Controls: `step` は終了の確認だけを持ち、見本の入力は `part#step(frame, shared, dt, state)` を 1 回呼ぶ。`loadDocs`・`docTable` は `part#load`・`part#reload` の行を足すだけ。
- View: `In` の `hero`・`heroBox` が `look = Slot.Look` の 1 欄になり、積みは `ZStack.leaf(part#draw(shared, look))` の 1 行（halo と hero は見本の中）。`quitPrompt` の出所は §3.4。
- Starts・E2e・DocSchemas: 見本の口の `starts`・`probes`・`brief`・`docFiles` を足す 1 行ずつ。見本の starts・probes は World でなく見本の状態を受け、骨組みが World へ持ち上げる（輪を作らないため。`Resources.liftStart` と同じ考え方）。
- 口の名前・引数の順は engine-skeleton-recipes.md §4.1 の部品の口（step・docFiles・reloadRows・probes）に合わせる。共有のコードは作らない（あちらは 3D で、まだ試作前）。

### 3.2 見本の置き場
`src/sample/`（見本のコード）に Doc の読み書き・主人公・見本のテスト・flow の 4 つを寄せる。置き方の決めと確かめること:
| 物 | 置き場 | 確かめること |
|---|---|---|
| コード | `src/sample/*.flix`（Sample・SampleDoc・KeysDoc） | flix は src のサブフォルダを読む（確か）。bin/fge refactor の索引もサブフォルダを拾うこと |
| テスト | 第一候補 `src/sample/Test*.flix`、だめなら `test/sample/`（その場合は消すフォルダが 2 つ） | `@Test` を src に置いて `flix test`・bin/fge test・lint の test-calc が拾うか。拾わなければ `test/sample/` |
| flow | `src/sample/walk.flow`（e2e/ の外）。骨組みは `e2e/quit.flow`（終了の確認だけ）を持つ | `make flow FLOW=src/sample/walk.flow` が通る。vocab.json の生成は見本なしでも通る |
| assets | `assets/sample.kind.json` などは**動かさない**（Studio の pattern・Doc の path・schema の path が assets/ 前提）。消す手に 4 ファイルを足す | rm の 1 手に含める（`rm -r src/sample assets/sample.* assets/player.keys.json assets/keys.schema.json`） |
| sprite.json の hero | 骨組みの sprite.json に hero を残す（見本の絵・消さなくても害は無い。atlas・PxShade の仕組みの手本が骨組みに残る） | 見本なしの描き出しが通る（絵 0 枚でも atlas が組める。TestGame の期待を見る） |

### 3.3 シンボリックリンク（engine 側に見本を 1 つ置いて共有）との比べ
| 観点 | 普通のフォルダで写す（おすすめ） | engine の 1 つへリンク |
|---|---|---|
| 担当が見本を直す | ゲームの中で閉じる | **リンク先の engine を書き換える**（他のゲームと engine が壊れる） |
| Windows | 影響なし | リンクに権限が要る・git の `core.symlinks` 次第で壊れる |
| zip・書き出し・配布 | そのまま | 実体化するかリンクが切れる（配った engine は読み取り専用・copyTemplate が u+w にしている所とも食い違う） |
| 見本を engine で直した時 | ゲームへ届かない（shadcn と同じ・既に決めてある形） | 届く（が、AI が書いたゲームの手が入った見本は壊れる） |
| 共有の価値 | 無し | 見本は game-starter だけの物で、共有先が他に無い |
結論: 普通のフォルダで写す。リンクは「共有する先が複数できた時」に後から選べる（`src/sample/` の形は変わらない）。

### 3.4 `quitPrompt`（終了の確認の文言）の置き場
見本の Doc に載っている骨組みの機能。選択肢: (a) `View` の定数にして Doc から外す（**おすすめ**・見本の Doc は「速さ」だけになり、見本を消しても骨組みは文言を持つ）(b) ThemeDoc に足す（色の Doc に文が入るので不自然）(c) 骨組みの小さな Doc を足す（Doc・schema・editor.resources が 1 組増える）。
おすすめの (a) は SampleDoc の欄と schema と TestDocs が 1 つ減る。文言を Doc から直したい需要が出たら (c) へ。

### 3.5 starter-trim の案との比べ
| 案 | 手数 | 守り続ける代金 | 変える量 |
|---|---|---|---|
| a+（入れ済み・手順の節・案内） | 9 → 3〜4（読んで外す手の数） | 節の文が古びる（実在の検査 1 本で防ぐ） | 小 |
| **本計画（A）** | 3（rm・つなぎ・project.json）・コンパイルエラー 0 | 見本なしの組みを門で守る・Part の口を保守 | 大（約 28 ファイル・§4） |
| b（starter-trim で却下） | 配線が残って 9 → 4 | — | 大 |
本計画は b と違い、**配線を 1 か所（Part・Slot）に束ねる**ので配線が残らない。a+ の節は、本計画が入ったら 6 行に短くなる（「見本の部分」の節を書き換える）。a+ の「実在の検査」（節のバッククォートのパスが在る）は残す。a+ の「テストを TestSample へ寄せる」は、本計画の `src/sample/` への移動に吸収される（別にやらない）。

## 4. 骨組み側の変更の大きさ
- 修正: World・Res・Controls・View・Starts・E2e・DocSchemas・Game（`Resources.liftStart` の 1 行になる見込み）の 8 ファイル。
- 新規: `src/Part.flix`・`src/Slot.flix`・`e2e/quit.flow`。
- 移動: SampleDoc・KeysDoc・主人公のコード（`src/sample/Sample.flix`）・テスト 3 本（TestStarts・TestDocs と TestRules の見本の分）・walk.flow・assets 4 本（動かさず、消す手に載せる）。
- 周辺: project.json（見本の 2 欄は残す）・AGENTS.local.md（節を 6 行へ）・README・go の scaffold_test（実在の検査）・Makefile（見本なしの門）。
- 合計で約 28 ファイル。見積もりは直近の同規模（starter-trim の段 2〜4 の実績 約 2 時間 ＋ 型の組み替え）から **3〜4 時間**（スパイク 30 分を含む）。

## 5. おすすめ・段・テスト・門
**おすすめ**: A（型の別名 4 本＋口の record）。普通のフォルダで写す。`quitPrompt` は View の定数へ。B（trait）は先に 30 分のスパイクをして、通れば Slot の差し替えを 1 行にする。

段（担当は段ごとに替え、段の終わりに `plans/starter-sample-folder.notes.md` へ書く。java・go・make を回す担当は同時に 1 人）:
0. **スパイク（30 分・sonnet）**: build/ の下の写しで次を試す。(i) 効果つきの関数（`\ Fs.FileRead`）を record の欄に入れて `Part.none()` と見本の両方が組めること。(ii) `@Test` を `src/sample/` に置いて flix test と bin/fge test と lint が拾うか。(iii) B の trait＋連想型が組めるか。結果で §3.1 の B と §3.2 のテストの置き場を決める。
1. **Part・Slot を足して見本を `src/sample/` へ**（絵の差 0）: 見本ありの組みで `bin/fge check`・`make test-game-starter`（`make new-game-check`）・render-all の差 0。
2. **見本なしを通す**: 見本なしの 5 行へ差し替えて `rm -r` の後に check → test → lint → render が緑（Part.none の手本が古びない保証）。
3. **手順と案内**: AGENTS.local.md の節を 6 行へ・scaffold.go の案内を新しい手順へ・scaffold_test の実在の検査・README。

門:
- `make new-game-check`（見本あり・70 秒）に加え、**見本なしの門を足す**: new-game-check の後に `rm -r src/sample …` と Slot.flix の差し替えを機械で流し、check → test → lint-flixlint → render-all を通す。長いので bin/fge test-select の「game-starter を直した時」と release の全量にだけ載せる。render の reference 比べ（title.png）は見本なしでは外す（主人公が無く絵が違うのは正）。
- `go test ./go/internal/scaffold`・`make lint ONLY=jargon`・`make check-docs-sync`（AGENTS.local.md の節を変えるので）。
- 画素差が出たら入れる前に止めて報告。
- 試し 1 本（捨て作業場・sonnet 1 人・AGENTS.local.md の 6 行だけを頼りに見本を外して改名）で手数を数える。合格は 3 手以内・コンパイルエラーの直し 0 回。

## 6. ほかのテンプレートへ広げるか
広げない。engine-skeleton-recipes §5.2 で hd2d・rpg・tidepool は bench へ移り、retro3d は後で消える。残るのは game-starter と sound-novel-starter だけで、sound-novel-starter の見本は「話の台本」で構造が違う。**game-starter-3d（骨組み＋部品の計画）は最初から 3D の主人公を持たない骨組み**なので、この問題は起きない。

## 7. 骨組み＋部品の計画とぶつかる所
- ぶつからない: あちらは game-starter-3d を新しく作り、2D の game-starter は「残す」（§5.1）。
- 近い所: 口の名前と引数の順（step・docFiles・reloadRows・probes）。本計画が先で小さいので、Part の口をそろえ、あちらは「2D の game-starter の Part が先行している」と見て同じ型の読み方を使う。共有のコードは作らない。
- 注意: engine-skeleton-recipes §4.1 の「部品の資源の線引き」「`_` を付ける」「空の record `{}` は書けない（Unit）」の決まりは Part・Slot にも当てはまる（見本なしの `Part.none()` は Unit で受ける）。
- starter-trim の a+（節・案内・実在の検査）は入り済みで、本計画の段 3 がその節を短くする。build-steps.md の T 行（-6 手）は、本計画が入ると見込みが -6 から -7〜-8 に上がる（手順を読む 3〜4 手がほぼ 0 になる）が、本計画は大きいので、T 行は a+ で数えたまま、本計画は別の行として足すのがおすすめ。

## 8. 人に決めてほしい事（おすすめ付き）
1. **形**: A（型の別名＋口の record）で進め、B（trait）は 30 分のスパイクで通れば後で畳む（おすすめ）か、最初から B にするか。
2. **`quitPrompt`**: View の定数にして Doc から外す（おすすめ）か、Doc に残すか。
3. **片付けの手数**: 3 手（rm・つなぎ・project.json の 2 欄。おすすめ）で受け入れるか、2 手に詰めるために engine を拡張して project.json の `editor.resources` を `src/sample/` の断片から合成するか（Studio 凍結中・engine 拡張は相談。おすすめは受け入れる）。
4. **見本なしの門**の置き場: test-select の「game-starter を直した時」と release の全量だけ（おすすめ）か、毎回の new-game-check にも載せるか。
5. **試し 1 本**（約 $0.5）を流す（おすすめ）。

## 9. やらない事
- 見本を外す作業を自動で行う道具（`fge new --bare` など）。見本なしの 1 本の別テンプレート。リンク（§3.3）。
- Studio・reference の絵・check-docs-sync の仕組みの変更。見本の名前（SampleDoc・KeysDoc）の整理（DocSpec・骨組みの計画と一緒）。
- 他のテンプレートへの展開（§6）。
