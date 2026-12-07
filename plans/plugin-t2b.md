# T2b: copy 種類の Plugin を `bin/fge plugin add` で 1 コマンドで足す（第 3 版・2026-12-07・review2 84 点を反映・人の答え入り）

元: plans/plugin.md §2・§5（T2b）・plans/plugin-samples.md・plugins/README.md・go/cmd_plugin.go・go/internal/plugins/{plugins,projectjson}.go・go/internal/doclookup/pluginhint.go。実例は /Users/abab/Desktop/plugin-samples/{crate-push,tiny-tactics,hop-run}。
**範囲**: plugin.md の T2b のうち **`copy` の `plugin add` と手順の 1 枚だけ**（骨組みの口 Ctx・Plugins.flix は含めない・段 7 と 6b の後）。
**v3 の変更**: v2 の「補足」の節を本文へ溶かして消した／問いの節を「決まった答え」（§9）に書き換えた／統合 `Add` の出力・全部一致で宣言なしの動き・`.DS_Store`・`--force` が越えない止め・古い engine の文言・templates の判定を足した。

## 1. 実例から分かったこと（今の手作業）
- 3 本とも、写したのは `plugins/<名前>/src/Plugin.flix`（初回だけ）・`src/Plugin/<Mod>.flix`・`test/TestPlugin<Mod>.flix` で、**中身は 1 字も変えない**（vitals は元と diff 0）。
- 置き場は game-starter 産のゲームの `src/Plugin.flix`・`src/Plugin/`・`test/`。`flix.toml` は触らない（Flix は src/ と test/ を全部拾う）。
- `project.json` の `plugins` は 3 本とも**書いていない**（copy の宣言を残す口が無かったため）。
- 同じ vitals を 2 本のゲームが写している。ゲームごとに写し先の版が割れるので、**元との差が分かる手段**が要る。
- ゲームの lint（`pub-no-caller` など）は写した物にも当たるが、テストの呼びも数えるので、**テストも必ず写す**（pub は全部テストが呼ぶ形）。
- 手探りで時間を食った所: ① `Plugin.flix` を上書きしてよいか ② テストをどこへ置くか ③ `use` の書き方（`Plugin.Vitals` を `use` する・engine は `use fge::Vec2`）④ どの口を呼ぶか。

## 2. `plugin add` の決め（engine 種類と copy を 1 本の `Add` で）
実行: ゲームのフォルダで `bin/fge plugin add <名前> [--force] [--engine <dir>]`。engine の `plugins/` は `lookupEngine` で引く（list・check と同じ）。

### 2.1 写す物と写し先（入れ子ごと）
| 元（engine） | 先（ゲーム） | 規則 |
|---|---|---|
| `plugins/<名前>/src/Plugin.flix` | `src/Plugin.flix` | 先に無ければ写す。先に在れば**触らない**（親 mod は共有）。在って元と違う時は 1 行だけ知らせる（`src/Plugin.flix は engine の物と違います（触りません）`） |
| `plugins/<名前>/src/Plugin/**/*.flix` | `src/Plugin/**`（同じ相対パス・フォルダは作る） | 2.2 の規則。novel の `src/Plugin/Novel/…` のような入れ子に備える |
| `plugins/<名前>/test/**/*.flix` | `test/**`（同じ相対パス） | 同上（テストも写す。pub-no-caller がテストの呼びを数えるため） |
| `plugin.json`・`*.flix` 以外（`.DS_Store` など） | 写さない | `Add` は `*.flix` だけ拾い、他は黙って飛ばす |

- 先に**全部のファイルと project.json を調べ**、1 つも書かずに止められる形にする（半分だけ写った状態を作らない）。
- 一致の判定は両方を CRLF→LF にそろえて比べる（autocrlf・エディタで CRLF になった写しを「違う」で止めない）。**書くのは元のバイト列のまま**。
- 出力のファイル名は `filepath.ToSlash`。
- `plugin check` は Plugin のフォルダの `.flix` 以外・隠しファイル・`src/` 直下の `Plugin.flix` 以外のファイルを止めるが、**`.DS_Store` は無視**する（mac で plugins/ に落ちても赤にしない）。4 本は今この止めに当たらない。

### 2.2 衝突・連鎖
| 状況 | 動き |
|---|---|
| 先が無い | 写す |
| 先が在って元と一致（CRLF そろえ後） | 「済み」。何もしない（再実行しても同じ） |
| 先が在って元と違う | **止める**（exit 1）。差のあるファイルを並べ、「残すなら何もしない・元へ戻すなら `--force`・差は `diff <元> <先>`」と出す。`--force` は差のあるファイルだけ上書き |
| 先に無いが、ゲームの別ファイルが同じ mod を宣言（二重 mod） | 止める。走査は go の実装内: ① 写し先ファイルそのものを除く ② Mod 名は plugin 名の変換でなく元ファイルの `mod` 行から取る ③ `test/` の `mod TestPlugin<Mod>` も見る（.flix への grep ではない） |
| **ファイルは全部一致・project.json の `plugins` に名前が無い** | **宣言だけ足す**（plugin-samples の 3 本はこの形）。出力 1 行（2.5）。テスト `TestAddDeclaresWhenFilesAlreadyMatch` |
| `requires` の連鎖 | **1 本の walk**（深さ優先・親が先）で種類ごとに振り分ける: `copy`＝写す・`engine`＝宣言だけ。engine→copy の親・copy→engine の親（novel→talk）の両方を同じ walk で。walk のエラー文は `requires <親>`の持ち主（子）の名前を出す（今は取り違えている） |
| 先に調べる範囲 | 連鎖の**全 Plugin の全ファイルの先の状態**・二重 mod・`src/Plugin.flix`・project.json が読めて `withPlugins` が通るか。1 つでも止めなら**何も書かない** |
| **`--force` が越えない止め** | 二重 mod・templates の下・project.json が壊れている・ゲームの根でない。`--force` は「差のあるファイル」だけ |

### 2.3 ゲームの設定ファイル
- `flix.toml`: 触らない。
- `project.json`: `plugins` へ名前を足す（`withPlugins` を engine・copy 共通で使う。他の字・欄の順を変えない）。`--force` の後も 1 回だけ足す（在れば足さない）。**版は書かない**（記録の代わりに再実行で差を見る）。

### 2.4 engine 束（確認済み・実装に含める）
`bin/lint-rules/stage-engine.json` の items へ `{"src":"plugins","dest":"plugins"}` を足す（bundle-zip・Studio の make stage-engine・ci/package-windows.ps1 が同じ一覧を通る）。足した後の確かめは bundle-zip を作って `unzip -l` で `plugins/*/plugin.json` が入ると 1 回見るだけ（`go/internal/fetchengine` のテスト用 stageRules は直さない）。
**古い engine の文言**（`lookupEngine` が engine の根 `mk/common.mk` を見つけたかで分ける）: 
- 見つけた＋`plugins/` が無い → 「この engine（<版>）には plugins/ がありません。`bin/fge engine-upgrade` で上げてください」exit 1（<版> は engine の Makefile の `VERSION :=`・`status.ReadEngineVersion`）。
- 見つからない（`repoRoot()` へ落ちた） → 「engine が見つかりません（--engine <dir> か local.mk の ENGINE）」exit 1。

### 2.5 ゲームの根と templates
- ゲームの根: cwd に `project.json`・`src/`・`flix.toml`。無ければ「ゲームのフォルダで流してください」exit 2。
- **engine の templates の下では止める**（テンプレへ写すと全ゲームへ配られる）。判定は文字列でなく `filepath.Rel(engine, game)` が `templates/` で始まるか（Windows の `\` も同じ）。`--force` でも越えない。

## 3. 出力（統合 `Add`）
**成功時は 5 行まで。** 1 行目が結果、残りが「次」。連鎖があっても行は増やさず、1 行目の中で区切る。**usage と「次」は頼んだ名前の Plugin の物だけ**（親の物は出さない）。

| 場合 | 出力 |
|---|---|
| copy 1 本（親なし） | `[plugin] vitals を足しました: 写した src/Plugin.flix（新規）・src/Plugin/Vitals.flix・test/TestPluginVitals.flix／project.json の plugins へ宣言: vitals` ＋ 次の 4 行（下） |
| 連鎖（例: novel→talk(engine)・rpg(copy)） | `[plugin] novel を足しました: 写した rpg・novel（5 ファイル）／engine 同梱で宣言だけ talk（src は写しません）／project.json の plugins へ宣言: talk・rpg・novel` ＋ 次の行。ファイルが 3 つを超える時は名前でなく数 |
| 全部一致・名前が無い | `[plugin] vitals は写し済み（元と同じ）。project.json の plugins へ宣言しました`（1 行のみ） |
| 全部一致・宣言済み | `[plugin] vitals は写し済み・元と同じです`（1 行のみ） |
| engine 種類 1 本 | 今の 1 行のまま（`project.json の plugins へ宣言しました: talk（src は写しません。engine に入っています）`）。「src は写しません」は **engine 種類の部分だけ**に付く |
| 止め | エラー数行（2.2）。何も書いていないことを 1 行で言う |

次の 4 行（copy を 1 本でも写した時。usage が空なら 2 行目を出さず 4 行）:
```
次: 1 bin/fge check → make test（写したテストは単体で緑になる形）
次: 2 呼ぶ所に 1 行足す → <頼んだ Plugin の usage>   （例: Plugin.Vitals.hurt(1, from, 1.0, v)）
次: 3 値（体力・無敵秒数など）は Doc から引数で渡す。Plugin へ直に書かない（/doc-design）
次: 4 型・引数は bin/fge api Plugin.<Mod>・宣言の一覧は bin/fge refactor outline src/Plugin/<Mod>.flix。写した物は直さない（直すなら先に engine の plugins/ を）
```
- **`usage`**: plugin.json の任意欄（呼び方の 1 行の例）。`Decl` に `Usage string` を 1 欄と、4 本の plugin.json への usage を**同じ変更で**入れる（`DisallowUnknownFields` のため順を守る）。`plugin check` は空でも通す。例は plugin-samples.md §2 の「ゲームへ足す 1 行」。
- 実例では、`bin/fge plugin add` を打つだけで 1〜2 手になることを合格線にする（§8）。

## 4. 手順の 1 枚（置き場と下書き）
**置き場: `agents-pack/guide/plugin.md`（新しい節）＋ `agents-pack/AGENTS.core.md` の既存の 1 行を今回で直す。**
- guide は `agents-pack/guide/*.md` をフォルダで拾う形（manifest.json に行は無い・novel.md と同じ。front matter は summary と keywords）。配り直しは `make sync-agents`。
- AGENTS.core.md の行（今: 「使い回せる部品（Plugin）を探す・使う | `bin/fge plugin list`・engine 同梱は … 手で写す」。「手で写す」が誤りになる）を次に替える（1 行・80 字以内）:
  `| 使い回せる部品（Plugin）を探す・足す | bin/fge plugin list → bin/fge plugin add <名前>（手順は bin/fge guide plugin） |`
- Studio の NewGame.flix との一致検査（check-agents-parity）は、Studio が凍結中でリリースの門（release-verify）から外れている（Makefile 1331〜1345 行）ので、待たずに今回の変更に含める。Studio 側の NewGame.flix が AGENTS の組み立てを持つため、行を変えた事を移行メモか notes に 1 行残す。
- `bin/fge guide` の末尾 1 行（`go/internal/doclookup/pluginhint.go` が出す）の copy 種類の案内「plugins/<名>/ を手で写す」を `bin/fge plugin add <名>` に直す。

### 下書き（agents-pack/guide/plugin.md）
```
### 部品（Plugin）を足す
summary: 使い回せる部品（体力・升の移動・横スクロールの体）をゲームへ足す手順
keywords: plugin, 部品, vitals, grid-move, grid-pick, platformer-body, 写す
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 何があるか見る（名前・種類・1 行説明） | `bin/fge plugin list`（`engine` は engine に同梱・`copy` はゲームへ写す） |
| 足す（ゲームのフォルダで） | `bin/fge plugin add <名前>`（copy は src/Plugin/・test/ へ写し、project.json の plugins へ宣言する） |
| 足した後に確かめる | `bin/fge check` → `make test`（写したテストは単体で緑・ゲームの Mod を引かない） |
| 呼ぶ（World の step・Controls から 1 行） | 出力の「次: 2」の例。型・引数は `bin/fge api Plugin.<Mod>` |
| 値（重力・体力・無敵秒数）を決める | ゲームの Doc に置き引数で渡す（Plugin へ直に書かない・`/doc-design`） |
| 写した物を直したい | まず engine の `plugins/<名前>/` を直す。ゲームの写しだけ直すと、再実行で「元と違う」で止まる |
| 元と同じかを確かめる・元へ戻す | `bin/fge plugin add <名前>`（一致なら「済み」・違えば差を出して止まる）・戻すなら `--force` |
| 写し先が詰まる（mod の二重・同名ファイル） | 止まった行のファイルを見る。ゲームの mod が `Plugin.<Mod>` を名乗っていないか |
```
（`.flix` を手探りで ls・cat する前に、まずこの節。）

## 5. テスト（go・`go/internal/plugins/`・`go/cmd_plugin`・`go/internal/doclookup/`）
実装は go だけ。tmp にゲームと engine の `plugins/` を作って流す（Flix・java・make は使わない）。名前は `plugins_test.go` の流儀に合わせる。
- `TestAddCopyWritesSrcAndTest` — vitals を足すと 3 ファイルができ、元とバイト一致・`plugins` に `vitals`。
- `TestAddCopyKeepsExistingPluginFlix` — `src/Plugin.flix` が在れば触らず、2 つ目だけ足す。
- `TestAddPluginFlixDiffers` — `src/Plugin.flix` が元と違う時は触らず、1 行だけ知らせて続ける。
- `TestAddCopyWritesNestedDirs` — `src/Plugin/Novel/X.flix` のような入れ子を同じ相対パスで写す。
- `TestAddSkipsNonFlixFiles` — 元の `.DS_Store`・`plugin.json` は写さず黙って飛ばす。
- `TestAddIsIdempotent` — 2 回流して 2 回目は「済み」・1 バイトも変わらない。
- `TestAddMatchesIgnoringCRLF` — 先が CRLF でも「一致」とみなし、上書きしない。
- `TestAddDeclaresWhenFilesAlreadyMatch` — ファイルが全部一致で project.json に名前が無い → 宣言だけ足す（1 行）。
- `TestAddStopsOnDifferingFile` — 先を直すと exit 1・**他のファイルも書かない**・差のあるファイル名が出る。
- `TestAddForceOverwritesOnlyDiffering` — `--force` で差のあるファイルだけ戻り、project.json へ 1 回だけ足す。
- `TestAddForceDoesNotCrossOtherStops` — `--force` でも二重 mod・templates の下・壊れた project.json では止まる。
- `TestAddStopsOnDuplicateMod` — 別ファイルに同じ mod（`src/` と `test/` の両方）。写し先自身は数えない（2 回目に自分で止まらない）。
- `TestAddDuplicateModUsesModLineName` — grid-move→GridMove のように plugin 名と mod 名が違っても mod 行から取る。
- `TestAddRequiresChainMixed` — engine→copy の親・copy→engine の親（novel→talk 型）の両方で、copy だけ写し engine は宣言だけ・1 行目の形。
- `TestAddWritesNothingWhenProjectJsonBroken` — project.json が壊れている時に 1 つも書かない（連鎖の後ろの 1 本が止めでも同じ）。
- `TestAddRefusesUnderTemplates` — engine の templates の下のゲームで止まる（`filepath.Rel`）。
- `TestAddNeedsGameRoot` — project.json の無いフォルダで exit 2。
- `TestAddKeepsProjectJsonFormat` — plugins の欄以外の字・欄の順が変わらない。
- `TestAddOutputIsFiveLinesOrLess` — 成功時 5 行以内・usage が空なら 4 行・usage は頼んだ Plugin の物だけ。
- `TestAddOutputUsesToSlash` — 出力のパスが `/` 区切り。
- `TestAddOldEngineMessage` — engine の根は見つかるが plugins/ が無い → 版つきの文言。根が見つからない → 別の文言。
- `TestPluginCheckIgnoresDSStore` — `.DS_Store` が plugins/ にあっても check は赤にしない（他の隠しファイル・`.flix` 以外は止める）。
- `TestPluginJsonUsage` — usage が読め、空でも check が通る。
- `TestPluginHintCopyUsesAdd`（doclookup）— guide の末尾 1 行が copy の時に `bin/fge plugin add <名>` を出す（古い「手で写す」の期待を直す）。
- `TestRealPluginsCopyIntoFreshGame` — 本物の `plugins/*`（copy 4 本）を空のゲームの形へ足し、ファイル数が合う（`.flix` の型検査はしない）。
- 既存 `AddEngine` の「copy は T2b」を期待するテスト・`cmd_plugin` の usage 文言のテストは、新しい動きへ直す。

## 6. やらないこと
- 2D 骨組みの受け口（`Ctx` の口・生成ファイル `Plugins.flix`・mixer の束ね・`bench/starter2d_plugins`）。plugin.md の T2b の残りで、段 7 と 6b の後。
- 版の記録・自動の追従（`plugin update`・`plugin diff`・lockfile）。再実行の「元と違う」止めで足りる間は足さない。
- `plugin remove`。消すのは手（src/Plugin/<Mod>.flix とテストを消し、plugins から名前を消す）。
- src を書き換える（`use` の自動挿入・呼び出しの自動配線）。呼ぶ 1 行は人（担当）が書く。
- engine（.flix）の変更・pub の追加。
- plugin.json の `engine` 版の下限の欄（決定済み: 今は入れない）。
- 3D 用・hooks を持つ Plugin の扱い（4 本は口を持たない）。

## 7. 変更一覧と engine（.flix）の拡張
**engine の .flix は触らない（0）。** 変えるのは次だけ:
- `go/internal/plugins/plugins.go`（`AddEngine`→`Add` に統合・入れ子の写し・CRLF そろえ・種類の振り分け・Check の `.DS_Store` 無視・Decl の usage）・`projectjson.go`（共通利用）
- `go/cmd_plugin.go`（register の説明と usage から「engine 種類だけ」を消す・`--force`・古い engine の文言・出力）
- `go/internal/doclookup/pluginhint.go`＋`pluginhint_test.go`（guide の末尾 1 行の copy の案内を `plugin add` に）
- `bin/lint-rules/stage-engine.json`（plugins を足す）
- `plugins/*/plugin.json` 4 本（usage）・`plugins/README.md`（「手で写す」を `plugin add` に）
- `agents-pack/guide/plugin.md`（新規）・`agents-pack/AGENTS.core.md` の 1 行（今回で直す）
.flix の変更が要ると分かったら、作る前に人へ相談する。

## 8. 段・門・見積り
| 段 | 内容 | 担当 | 門 |
|---|---|---|---|
| 1 | `stage-engine.json` へ plugins を足し、bundle-zip の `unzip -l` で 1 回確かめる | go/make を回す担当 | `plugins/*/plugin.json` が束に入る |
| 2 | go: `Add`（統合）・衝突判定・出力・usage・古い engine の文言・pluginhint・テスト | go を回す担当 1 人 | `make test-go`（plugins・cmd_plugin・doclookup）・`plugin check` |
| 3 | plugin.json 4 本の usage・README・guide の節・AGENTS.core.md の 1 行・`make sync-agents` | 文書 | `bin/fge plugin check`・agent-eval の 1 本（「vitals を足す」が `plugin add` 1 回で済むか・`ls`/`cat` の回数） |
| 4 | 実物: 4 本を**別々の新しい game-starter へ 1 回ずつ**＋4 本を重ねる 1 回で `bin/fge check`・`make test`・`bin/fge lint`。plugin コマンドが未リリースなので、ゲームの `local.mk` の `ENGINE :=` か use-engine で作業中の engine を指す | flix を回す担当（java は 1 人の枠で順に） | 緑（engine の plugins/*.flix は engine の門で型検査されないので、これが唯一の裏付け） |
見積り: 段 1 が 0.5 h・段 2 が 4〜5 h・段 3 が 1〜1.5 h・段 4 が 1〜1.5 h。合計 約 7〜8.5 h（推測）。
合格線: 実例の手探り（約 70 回・5 分）が、`bin/fge plugin list` → `bin/fge plugin add <名前>` → 出力の「次」の 3 手になること。

## 9. 決まった答え（人・12-07）
問い 1〜4・6・7 は推しのとおり、問い 5 は (b)。
1. 衝突: 止めて差を出し、`--force` で元へ戻す（二重 mod・templates・壊れた project.json は `--force` でも止まる）。
2. 版の記録: しない（`plugins` は名前の配列のまま。再実行の「元と違う」で見る）。
3. 手順の置き場: `agents-pack/guide/plugin.md`（新しい節）＋AGENTS.core.md の既存の 1 行を直す。
4. `usage`: plugin.json の任意欄に足す（`Decl` と 4 本を同じ変更で）。
5. **AGENTS.core.md の行は今回で直す**（Studio は凍結中で check-agents-parity はリリースの門から外れている＝Makefile 1331〜1345 行。待たない）。
6. 二重 mod の先の検査: 残す。
7. engine の templates の下: 止める（`filepath.Rel`）。
残る問いは無し。
