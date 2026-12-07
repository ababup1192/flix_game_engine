# Doc を足す手数を「Doc の宣言 + 数行」へ縮める（テンプレと engine の口の計画）

状態: 計画 第 3 版（レビュー 1（72 点）・レビュー 2（84 点）を受けて直した。コードは未着手）。引き継ぎメモは `plans/doc-one-line.notes.md`。
物差し: fge guide・テンプレを見た AI が迷わず・少ない手で Doc を足せるか。汎用性（rpg・hd2d など private へ移るテンプレでも使えるか）。

## 1. 今の形（2D の game-starter。3D も同じ形）

Doc を 1 つ足すたびに直す所:

| # | ファイル | 直す所 | 何をしているか |
|---|---|---|---|
| 1 | `src/doc/XDoc.flix` | Rec・defaults・spec・path・loadOr | 欄の宣言（DocSpec・DocField） |
| 2 | `src/Res.flix` | `Docs` の欄 | 読んだ Doc の組（読む所と組む所の受け渡し） |
| 3 | `src/Res.flix` | `Res` の欄 | 描く元 |
| 4 | `src/Res.flix` | `build` の 1 項 | Docs → Res（導出の欄＝アトラスもここで作る） |
| 5 | `src/Res.flix` | `withX` | 読み直しで欄を差し替える |
| 6 | `src/Controls.flix` | `loadDocs` の 1 項 | 起動時に読む |
| 7 | `src/Controls.flix` | `docTable` の 1 行 | 保存即反映・F1・Studio の「表示中」 |
| 8 | `src/dev/DocSchemas.flix` | `files` の 1 行 | TestDocs の照らしと doc-schema の書き直し |
| 9 | `test/TestRules.flix` | `res()` の Docs の直書き | テストの描く元（数えられていないが、足さないと型が合わず落ちる） |
| – | `project.json` | `editor.resources[]` | Studio のタブ（JSON。この計画では手で書くまま） |

### 段 0 で引いた結果（索引で引いた使う所）

テンプレの索引（2D・3D とも 12/7 09:09 に作り直した物）の `build/refactor/spans-resolved.refs.tsv` から引いた（`usages` は `--cached` を受けず java を起こすので、索引のデータを直に読んだ）。

| 名前 | 2D の使う所 | 3D の使う所 |
|---|---|---|
| `Res.Docs` | Controls.loadDocs・Game.app・Res.build | 同じ + `test/TestLevel.docs` |
| `Res.build` | Game.app・`TestGame` 2 本・`TestRules.res` | Game.app・`TestLevel.testEveryPlaceStandsOnTheFloor`・`TestRules.res` |
| `Controls.docTable` | Game.app | Game.app |
| `Controls.loadDocs` | Main・E2e 2・FlowVideo・SceneRender・TestGame 2・TestStarts | Main・E2e 2・FlowVideo 2・SceneRender・TestLevel・TestStarts |
| `*Doc.loadOr` | Controls.loadDocs・Controls.docTable だけ | 同じ（PlacesDoc は `load` で、ほかに `TestStarts:31`） |
| `*Doc.path` | Controls.loadDocs・Controls.docTable・DocSchemas.files だけ | 同じ（PlacesDoc.path はほかに `TestStarts:31`） |
| `*Doc.spec` | DocSchemas.files と自分の mod（ThemeDoc は `colorOf` も） | DocSchemas.files と自分の mod |
| `Res.with*` | Controls.docTable（`withSprites` はほかに `TestHero:38`） | Controls.docTable だけ |
| `Res.spritePath`・`shaderPath`（2D） | Controls.loadDocs・loadShader・docTable だけ | – |

`src/dev/Shots`・`Starts` は上のどれも使わない。

### なぜ分かれているか（型の理由）

- **Docs と Res が別の型**: 読む（`Fs.FileRead`）所と組む（純粋）所を分けるため。Res には Doc から導く欄（2D のアトラス `atlas`・`atlasKey`、3D の `post`・`level`）があり、Docs には無い。
- **loadDocs と docTable が別**: `DocTable.Entry[w]` の `reload` は `With[Res, World] -> With[Res, World]` に閉じた関数で、行から「Res だけを読む関数」を取り出せない。だから起動時の読み込みを表から作れず、`loadDocs` に同じ読み込みをもう一度書く（2D の `loadShader` は両方から呼ばれる。片方だけ直すと起動と読み直しで値が食い違う）。
- **DocSchemas が別の表**: `DocSpec.file` は Doc の型を Object へ消した `FileCheck` を返すので Doc の違う物を 1 つの List に並べられるが、docTable の行は schema を知らない。
- **with* が要る**: Flix の record は欄を名前で回す手段が無く（行多相は「その欄がある」までしか言えない）、`{ game = d | res }` をどこかに 1 回書くしかない。導出の欄がある Doc（theme・sprites）は差し替えと同時に作り直す。
- **Doc を enum で包む**: 型検査が大きな record を展開しないため（`GameDoc.Doc(Rec)`）。読む所で包む関数（`Doc.Doc`）が要る。

### 汎用性の材料（直さない）

- **rpg-starter**: DocSpec を使わない手書きの loader が 13 本。settle が行ごとに違う（`settleParty`・`WorldBattle.settle`・`WorldField.settle`・`WorldTalk.close`）。同じ docId の行が複数（`map`・`sprite`）、`DocTable.withoutReloadAll`・`withoutWatch` を被せる行、Doc どうしの依存（`MapDoc.loadTable(items)`・パレットで作り直すアトラス）、`Map[SheetId, PxSpriteDoc.Doc]` の Doc。`Res.loadDocs` はすでに Res 側にあり、導出の欄（sheets・foeSheets・arts）を build で 1 回だけ作る。
- **hd2d-starter**: `Res.loadDocs` が `Result`（地図が読めなければ止める・`loadDocsOrBug`）。DocSpec の Doc は `TownLook` 1 本。settle は全行 `World.settle`（keys だけ `(_, w) -> w`）。
- つまり今いちばん効くのは game-starter 2D・3D と、そこから作るゲーム。rpg・hd2d は「読み直しと schema の表」は使えても、「起動の読み込みを表から」は使わない見込み（2 つ目の使い手はまだいない）。
- engine は `flix.toml` で `0.127.0` の package として入る。engine に口を足すと engine のリリースとテンプレの版上げ・移行メモが要る。

## 2. 共通の形: Res だけを受ける「Doc の行」の表

B0・B（と、C の下ごしらえ）に共通する考え方。起動時の読み込みは「既定値の Res に、表の全行の読み込みを順に掛ける」と同じ。
Res だけを受ける行を持てば、`loadDocs`・`docTable`・`DocSchemas.files` はどれも表から作れて、`Docs` と `build` が要らなくなる。
行は Doc の型 `d` を closure の中に閉じ込めるので、違う Doc を 1 つの List に並べても Object への型消しは要らない。

### 形を 1 つに決める（B0 と B で同じ名前・同じ形）

B0 でも B でも、`DocFile` と `DocRow` は `docs/flix-conventions.md` の「非 pub の enum + pub type alias」で閉じた型にし、外は下の口だけを使う。
欄を直に読ませない（`f#load()` のような読み方が外に漏れると、B へ上げる時に呼ぶ所が全部替わる）。closure の欄を呼ぶ書き方は、engine の `App.withDocTable`・`DocTable.reloadAll` と同じ `let f = x#load; f(…)` にそろえる。

```flix
/// Doc 1 種のファイルの宣言（欄の宣言・既定値・包む関数・Doc の置き場・schema の置き場）。
pub type alias DocFile[d] = DocFileOf[d]       // 中: { path = String, load = Unit -> d \ Fs.FileRead, check = DocSpec.FileCheck }
pub def docFile(spec: DocSpec.Spec[r], seed: r, wrap: r -> d, paths: { doc = String, schema = String }): DocFile[d]
pub def pathOf(f: DocFile[d]): String
pub def loadFile(f: DocFile[d]): d \ Fs.FileRead       // DocSpec.loadOr(spec, seed, path) を wrap で包む
pub def checkOf(f: DocFile[d]): DocSpec.FileCheck      // DocSpec.file(spec, seed, path, schemaPath)

/// Doc 1 つぶんの、描く元（res）だけを読み直す行。World は出てこない（Res → World の向きを作らない）。
pub type alias DocRow[res] = DocRowOf[res]      // 中: { docId = String, path = String, load = res -> res \ Fs.FileRead, check = Option[DocSpec.FileCheck] }

/// schema の照らしに載る行（DocSpec で宣言した Doc）。
pub def docFileRow(docId: String, file: DocFile[d], set: (d, res) -> res): DocRow[res]
/// schema の照らしに載らない行（手書きの loader。ドット絵・シェーダー・PlacesDoc）。path は 1 回だけ渡し、監視する path と読む path をそろえる。
pub def docRow(docId: String, path: String, load: String -> d \ Fs.FileRead, set: (d, res) -> res): DocRow[res]
/// 起動時の読み込み（下の「loadAll が読む物」）。
pub def loadAll(rows: List[DocRow[res]], seed: res): res \ Fs.FileRead
/// App.withDocTable へ渡す表。中は既存の Resources.reloadRow（settle は (_, w) -> w）。
pub def toDocTable(rows: List[DocRow[res]]): List[DocTable.Entry[Resources.With[res, w]]]
/// DocSpec で宣言した行だけの照らしの組（TestDocs の checkFiles と doc-schema の writeSchemas へ）。
pub def fileChecks(rows: List[DocRow[res]]): List[DocSpec.FileCheck]
```

型 2 つ・口 9 つ（作る 3・読む 3・表から作る 3）。`pathOf`・`loadFile`・`checkOf` は `docFileRow` の中から呼ぶ。B0 では同じ mod の中なので pub でなくてよい（外の呼び手が出るまで private。pub-no-caller に当たらない）。

`*Doc.loadOr` の後処理: 2D の GameDoc・KeysDoc・ThemeDoc、3D の GameDoc・KeysDoc・LookDoc・WalkDoc の `loadOr` は、どれも `Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))` だけで後処理は無い（`show --cached` で確かめた。KeysDoc の「空なら既定」は DocField.keyList の中）。だから `wrap` は `Doc.Doc` だけで読み込みの結果は変わらない。後処理を持つ Doc を足す時は、その後処理を `wrap` に入れる（`r -> Doc.Doc(fixUp(r))`）と guide に 1 行書く。

名前: engine では asset がテクスチャ・音・フォントの意味ですでに使われている（`LoadProgress.AssetDownloads`・`App.withMissingAssets` など）ので使わない。
「置き場の決まった Doc のファイルの宣言」なので `DocFile`（作り口 `docFile`・行は `docFileRow`）。

### loadAll が読む物（決め）

- **表の全行を、並びの順に 1 回ずつ読む**。保存即反映（Watch）・F1（ReloadAll）のどちらに載るかは「いつ読み直すか」の話で、起動時は全部の Doc が要るので見ない。
- 今入れる行の型には `ReloadOn` も settle も持たせない（2D・3D に使う所が無い）。後で `withoutWatch`・`withoutReloadAll` を被せる口を足す時は、**Entry → Entry の関数で持たない**。関数で持つと loadAll は Entry を作って中を見ないと分からず、作っても `reloadOn` の欄しか見えない（読み込みが何回走るかは分からない）。行の型に `reloadOn = DocTable.ReloadOn` の値を欄で持ち、toDocTable だけが使う。
- 行の並びは「導出の欄を作り直す行は、生成する元がそろう最後の行」に置く（下の注記）。

### 行の順の注記（アトラス）

`Res.defaults()` は空のドット絵（`PxSpriteDoc.empty()`）でアトラスを生成、docRows の並び（game・keys・theme・sprite・shader）では theme の行も sprites が空のうちに生成する。
中身のある生成は sprite の行の 1 回だけで、今と同じ。sprite を theme より前に置くと重い生成が 2 回になるので、
docRows の頭に「アトラスを作り直す行（theme・sprite）は、生成する元が全部そろう行を最後に置く」と 1 行書く。F1 の一括は今も 2 回生成していて変わらない。

## 3. 案

### 案 A: DocFile と、DocSchemas を表から作る口だけ（小さい）

`DocTable.Entry` に schema を持たせて `DocTable.fileChecks(rows)` で DocSchemas を表から作る。with* は行の中の `(d, r) -> { game = d | r }` で済む。

- 減る所: with*・DocSchemas。7→5 か所。Docs・build・loadDocs と読み込みの 2 重書きは残る。
- `DocTable.Entry` に欄を足すと、`DocTable.row` を使わず record を直に組んでいるゲームが壊れうる。減る量に対して engine の型を変える危険が大きいので推さない。

### 案 B0: engine を直さず、テンプレの中に行の表を置く

上の `DocFile`・`DocRow` と口を、テンプレの `src/doc/DocRow.flix`（mod `DocRow`、約 40 行）に置く。中は既存の `Resources.reloadRow`・`DocSpec.loadOr`・`DocSpec.file` を呼ぶだけ。engine のリリースも版上げも要らない。

```flix
// src/doc/DocRow.flix（テンプレ。約 40 行）
mod DocRow {
    use fge::{DocSpec, DocTable, Resources}

    enum DocFileOf[d]({ path = String, load = Unit -> d \ Fs.FileRead, check = DocSpec.FileCheck })
    pub type alias DocFile[d] = DocFileOf[d]
    enum DocRowOf[res]({ docId = String, path = String, load = res -> res \ Fs.FileRead, check = Option[DocSpec.FileCheck] })
    pub type alias DocRow[res] = DocRowOf[res]

    pub def docFile(spec: DocSpec.Spec[r], seed: r, wrap: r -> d, paths: { doc = String, schema = String }): DocFile[d] =
        DocFileOf.DocFileOf({ path = paths#doc, load = () -> wrap(DocSpec.loadOr(spec, seed, paths#doc)),
                              check = DocSpec.file(spec, seed, paths#doc, paths#schema) })
    def pathOf(f: DocFile[d]): String = { let DocFileOf.DocFileOf(r) = f; r#path }
    def loadFile(f: DocFile[d]): d \ Fs.FileRead = { let DocFileOf.DocFileOf(r) = f; let load = r#load; load() }
    def checkOf(f: DocFile[d]): DocSpec.FileCheck = { let DocFileOf.DocFileOf(r) = f; r#check }

    pub def docFileRow(docId: String, f: DocFile[d], set: (d, res) -> res): DocRow[res] =
        DocRowOf.DocRowOf({ docId = docId, path = pathOf(f), load = res -> set(loadFile(f), res), check = Some(checkOf(f)) })
    pub def docRow(docId: String, path: String, load: String -> d \ Fs.FileRead, set: (d, res) -> res): DocRow[res] =
        DocRowOf.DocRowOf({ docId = docId, path = path, load = res -> set(load(path), res), check = None })
    pub def loadAll(rows: List[DocRow[res]], seed: res): res \ Fs.FileRead =
        rows |> List.foldLeft((acc, row) -> { let DocRowOf.DocRowOf(r) = row; let f = r#load; f(acc) }, seed)
    pub def toDocTable(rows: List[DocRow[res]]): List[DocTable.Entry[Resources.With[res, w]]] =
        rows |> List.map(row -> { let DocRowOf.DocRowOf(r) = row; Resources.reloadRow(r#docId, r#path, r#load, (_, w) -> w) })
    pub def fileChecks(rows: List[DocRow[res]]): List[DocSpec.FileCheck] =
        rows |> List.filterMap(row -> { let DocRowOf.DocRowOf(r) = row; r#check })
}
```

置き場を `src/doc/` にする理由: `src/doc/` は直前のコミット（f560efe9c）で Doc の宣言の置き場にしたばかりで、DocRow は宣言ではなく配線だが、Doc の mod（`file()`）から呼ばれ Res より下の段にある。`src/` の直下に置くと「遊びの動きを書くファイルだけが並ぶ」決まりを崩し、`src/dev/` は開発用の道具の置き場なので、実行時に使う DocRow を置けない。

### 2D と 3D の DocRow.flix をそろえる検査

`DocRow.flix` は 2D と 3D に同じ物を置く。黙って食い違わないように、engine の `make lint` に「`templates/game-starter/src/doc/DocRow.flix` と `templates/game-starter-3d/src/doc/DocRow.flix` がバイトで同じ」を 1 本足す（テンプレどうしで同じであるべきファイルを比べる検査がすでにあれば、その表に 1 行足す。実装の時に探す）。
テストは 2D にだけ置く（バイトで同じなので 3D で同じテストを回しても新しく分かることが無い）。

### 案 B: 同じ物を engine に置く

`DocFile` と 4 つの口（`docFile`・`pathOf`・`loadFile`・`checkOf`）を `src/engine_world/DocSpec.flix` に、
`DocRow` と 5 つの口（`docFileRow`・`docRow`・`loadAll`・`toDocTable`・`fileChecks`）を `src/engine_world/Resources.flix` に足す（新しいファイルは作らない。layers.json の振りを変えない。Resources は app・DocSpec は framework で、app → framework は deps にある）。
レビュー 1 の「口を最小に」に従い、`settleOn`・`mapEntry`・`unnamed`・`defaultsOf` は**入れない**（2D・3D に使う所が 0。2 つ目の使い手が出てから）。

- B0 から B へ上げる時の対応表（名前は同じで、置き場と型の名前だけが分かれる）:

  | B0（テンプレ） | B（engine） | テンプレで直す所 |
  |---|---|---|
  | `DocRow.DocFile[d]`・`DocRow.docFile` | `DocSpec.DocFile[d]`・`DocSpec.docFile` | 各 `*Doc.file()` の型と作り口（2D 3 つ・3D 4 つ） |
  | `DocRow.pathOf`・`loadFile`・`checkOf`（private） | `DocSpec.pathOf`・`loadFile`・`checkOf`（pub。Resources が呼ぶ） | 無し |
  | `DocRow.DocRow[res]` | `Resources.DocRow[res]` | `Res.docRows` の型 |
  | `DocRow.docFileRow`・`docRow` | `Resources.docFileRow`・`docRow` | `Res.docRows` の各行 |
  | `DocRow.loadAll`・`toDocTable`・`fileChecks` | `Resources.loadAll`・`toDocTable`・`fileChecks` | Controls・Game・DocSchemas の 1 行ずつ |
  | `src/doc/DocRow.flix`・そろえる検査 | 消す | 2 つのファイルと検査の 1 本 |

  1 つの mod 名の置き換えでは済まず、`DocFile` の側（DocSpec）と行の側（Resources）に分かれる。テンプレで直すのは 2D で約 12 か所・3D で約 14 か所（上の表の右の列）。
- engine の L4（参照 0 の pub）: `pathOf`・`loadFile`・`checkOf` は Resources が呼ぶ。`docFileRow`・`docRow`・`loadAll`・`toDocTable`・`fileChecks` は `engine_world/test/TestResources.flix` のテストが呼ぶ（publicApi には足さない）。

### 案 C: Go の道具（codegen）で小さな宣言から Doc の .flix と配線を作り `src/gen/` へ置く

人の感想「flix がメタプログラミングできればもっとスマート」への答え。Flix には record の欄を回す手段も macro も無いので、Flix の外で作る。

宣言（例 `src/doc/game.doc.json`。1 Doc 1 ファイル）:

```json
{ "id": "game", "module": "GameDoc", "res": "game",
  "doc": "assets/mygame.game.json", "schema": "assets/game.schema.json",
  "fields": [
    { "key": "heroSpeed", "kind": "float", "default": 120.0, "range": [0, 600], "label": "主人公の速さ（px/秒）", "group": "tuning" },
    { "key": "title", "kind": "text", "default": "My Game", "label": "表紙の題", "group": "text" }
  ] }
```

`bin/fge gen-docs` が作る物: `src/gen/GameDoc.flix`（Rec・Doc の enum・defaults・spec・docFile。今の GameDoc.flix と同じ中身）と、
`src/gen/ResDocs.flix`（全 Doc の欄を持つ `ResDocs.Docs` の record・defaults・行の表）。

#### 2D で EnemyDoc を足す時の差分（C）

```diff
+ src/doc/enemy.doc.json              （欄の宣言。手で書くのはここだけ）
+ src/gen/EnemyDoc.flix                （生成物）
~ src/gen/ResDocs.flix                 （生成物。enemy の欄と行が増える）
  project.json editor.resources[] に 1 件・assets/mygame.enemy.json
```

手で書くのは JSON 1 つ。ただし Res を作るには 2 通りあり、どちらも弱みがある:

- (C1) Res まで生成する: Res の導出の欄（アトラス・post・level）とその作り直し（withTheme）は JSON に書けない（Flix の型と式を JSON に書くことになる）。導出の欄を持つ Doc は手書きの関数名を JSON に書く（`"set": "Res.withTheme"`）しかなく、JSON の中に Flix の名前が入り refactor の usages に出ない。
- (C2) Doc の部分だけを `res#docs` に入れる: Res に `docs = ResDocs.Docs` の 1 欄を持たせる。今 `res#theme`・`res#keys` と読んでいる所が全部 `res#docs#theme` になり、読む手が 1 段増える。

#### 元が 2 か所になる弱みと、作り直し忘れを止める検査

- 元は JSON、読む物は生成した .flix。`bin/fge refactor show GameDoc.spec` は `src/gen/` を指すので、AI が生成物を直して次の生成で消える。止め方: 生成物の頭に「生成物・手で直さない・元は src/doc/game.doc.json」の 1 行、lint-forbid に「`src/gen/` を手で書き換えたら止める」（生成し直した結果とバイトで比べる）。
- 作り直し忘れ: `bin/fge gen-docs --check` が JSON から作り直した結果と `src/gen/` を比べ、違えば止める。`bin/fge check`（flix を回す前）と precommit に入れる。engine の `gen-rules`（docs → .claude/rules）と同じ形。
- DocField の種類（float・int・text・textList・keyList・bool・hex・rgb・vec2・choice・record、range・label・group）を Go の側にも写す。DocField に種類を足すたびに Go も直す（2 か所目の元）。`choice` の値の enum や `record` の入れ子は JSON から Flix の型名を書くことになる。
- Doc の中に手書きの関数がある物（ThemeDoc.colorOf・KeysDoc の「空なら既定」）は、生成物と同じ mod に置けるか未確定（Flix で 1 つの mod を 2 ファイルに分けられるか）。分けられないなら、そういう Doc は生成の外に残す。

#### Studio・schema との関係

- schema は今と同じく DocSpec.writeSchemas（doc-schema の task）が spec から書く。生成器が schema を直に書くと書き手が 2 つになるので書かせない。
- Doc の既定値は JSON の `default` と `assets/mygame.game.json` の 2 か所に残る（今の defaultRec と同じ）。
- `editor.resources[]` は生成器が書かず、`--check` が「宣言の id・doc・schema が editor.resources にあるか」を照らすだけ（project.json は人と Studio が書く）。

#### 汎用性

- `bin/fge` は engine と一緒に配られるので private のテンプレでも動く。ただ rpg の Doc は手書きの loader（Map の Doc・Yarn・Doc どうしの依存）が大半で、生成の対象は DocSpec で書ける平らな Doc だけ。hd2d も DocSpec の Doc は 1 本。今のテンプレでは効く所が狭い。
- 生成器は Flix の口（DocField・行の表）を知っていないと書けないので、Flix の口を変えるたびに生成器と揃える仕事が増える。

## 4. B0（と B）で書き換えた後の 2D

`src/doc/GameDoc.flix`（path と loadOr の代わりに docFile。defaults はテストが期待値に使うので残す。B0 は `DocRow.docFile`、B は `DocSpec.docFile`）:

```diff
-    pub def path(): String = "assets/mygame.game.json"
+    /// 置き場と schema の置き場。読むのも照らすのもここから（Res.docRows）。
+    pub def file(): DocRow.DocFile[Doc] =
+        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.game.json", schema = "assets/game.schema.json" })
 ...
-    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
-    pub def loadOr(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))
```

`src/Res.flix`:

```flix
    pub type alias Res = {
        game = GameDoc.Doc, keys = KeysDoc.Doc, theme = ThemeDoc.Doc, sprites = PxSpriteDoc.Doc,
        atlas = PxSpriteAtlas.Baked, atlasKey = String, shader = ShaderDoc.Spec
    }

    /// Doc が 1 つも読めない時の描く元（テストもこれを使う）。
    pub def defaults(): Res =
        let (baked, key) = bakeAtlas(ThemeDoc.defaults(), PxSpriteDoc.empty());
        { game = GameDoc.defaults(), keys = KeysDoc.defaults(), theme = ThemeDoc.defaults(), sprites = PxSpriteDoc.empty(),
          atlas = baked, atlasKey = key, shader = ShaderDoc.demoSurface() }

    /// Doc の表。起動時の読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしは、どれもこの 1 枚から作る。
    /// docId は project.json の editor.resources[] の id。起動時は上から順に 1 回ずつ読む。
    /// アトラスを作り直す行（theme・sprite）は、生成する元が全部そろう行（sprite）を最後に置く。
    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }),
        DocRow.docFileRow("keys", KeysDoc.file(), (d, r) -> { keys = d | r }),
        DocRow.docFileRow("theme", ThemeDoc.file(), withTheme),
        DocRow.docRow("sprite", spritePath(), PxSpriteDoc.load, withSprites),
        DocRow.docRow("shader", shaderPath(), p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { shader = d | r })
    }
```

消える物: `Res.Docs`・`Res.build`・`withGame`・`withKeys`・`withShader`・`Controls.docTable`・`Controls.loadShader`。`withTheme` は Res の中だけになるので private にする。`withSprites` は `test/TestHero.flix:38` が呼ぶので pub のまま（索引で引いた）。

`src/Controls.flix`（名前は残す。返す型だけ替わるので、呼ぶ 8 か所は直さなくてよい。`loadRes` へ替えない理由: `loadDocs` は rpg・hd2d の `Res.loadDocs` と `docs/startup.md` も使う「起動時に Doc を読む入口」の名前で、game-starter だけ替えると同じ役の名前が 2 つに分かれる）:

```diff
-    pub def loadDocs(): Res.Docs \ Fs.FileRead = { game = GameDoc.loadOr(GameDoc.path()), ... }
-    def loadShader() ...
-    pub def docTable(): ... （5 行）
+    /// 起動時と描き出しが同じ形で読む描く元（Res.docRows の全行を既定値の上に順に読む）。
+    pub def loadDocs(): Res.Res \ Fs.FileRead = DocRow.loadAll(Res.docRows(), Res.defaults())
```

`src/Game.flix`:

```diff
-    pub def app(docs: Res.Docs): ... =
-            init = Resources.of(Res.build(docs), World.initial()),
+    pub def app(res: Res.Res): ... =
+            init = Resources.of(res, World.initial()),
-            |> App.withDocTable(Controls.docTable())
+            |> App.withDocTable(DocRow.toDocTable(Res.docRows()))
```

書き換える所の一覧は、段 0 の索引の結果（下の「段 0 で引いた結果」）から作った。`src/dev/Shots`・`Starts`・`E2e`・`render/*`・`test/TestStarts`・`TestHero` には `Res.Docs` の直書きも `Res.build` も無い（E2e・render・TestStarts は `Controls.loadDocs()` を呼ぶだけで、型が替わっても直さない）。

- `src/dev/DocSchemas.flix`: `files()` が `DocRow.fileChecks(Res.docRows())` の 1 行になる（Doc ごとの行は無い）。
- `test/TestRules.flix`: `res()` が `Res.defaults()` になる。
- `test/TestGame.flix`: `Res.build(docs)` を `docs` に、`Res.build(Controls.loadDocs())#atlas` を `Controls.loadDocs()#atlas` に。
- `src/dev/render/FlowVideo.flix` の `Controls.loadDocs()#game` は Res にも `game` があるので直さない。
- lint の rule-to-view の文言「Doc を読む所は App の境目に置く」との関係: 読み込みの closure は Res（規則の側）に並ぶが、呼んでいるのは Doc の mod と `DocRow` で Controls ではないので規則には当たらない。読み込みを**走らせる**のは今と同じ Controls.loadDocs（を呼ぶ Main・Game の側）。

### 3D

`hero`（`Hero.loadOrBug`、`IO + LoadProgress`）は読み直さない物なので表に載せず、`Res.defaults(hero)` の引数にする:
`loadDocs() = DocRow.loadAll(Res.docRows(), Res.defaults(Hero.loadOrBug()))`。`level = Level.build()` は defaults の中。
`look` の行は `withLook`（post を作り直す）を set に渡す。`places`（PlacesDoc.load、DocSpec でない）は `docRow`。
`TestRules.res()` は `Res.defaults(Nil)`、`TestLevel` の `docs(): Res.Docs` は型を `Res.Res` へ、`TestLevel.testEveryPlaceStandsOnTheFloor` の `Res.build(docs())` は `docs()` へ。
`PlacesDoc.load`・`PlacesDoc.path` は `test/TestStarts.flix:31` が呼ぶので pub のまま。

### 2D で EnemyDoc を足す時の差分（B0・B 共通）

```diff
+ src/doc/EnemyDoc.flix                       （Rec・defaults・spec・file。今と同じ書き方）
  src/Res.flix
+        enemy = EnemyDoc.Doc,                                                       // Res の欄
+          enemy = EnemyDoc.defaults(),                                              // defaults
+        DocRow.docFileRow("enemy", EnemyDoc.file(), (d, r) -> { enemy = d | r }),   // docRows
  project.json editor.resources[] に 1 件（今と同じ）・assets/mygame.enemy.json・bin/fge task doc-schema
```

**7（+TestRules）か所・4 ファイル → Doc の宣言 + Res の 3 行（1 ファイル）**。足す行は約 10 行（Docs 1・Res 1・build 1・with* 2・loadDocs 1・docTable 1・DocSchemas 1・TestRules 1）から 3 行。with* の 2 行は def 1 つ（doc コメントを除いた宣言の行と本文の行）を数えた。
3 行が 1 つのファイルに並ぶので、欄や defaults を書き忘れれば Res.flix の中で型エラーになる。

### AI が覚える口の数（正しく数える）

- 表を組む時（テンプレが 1 回書く）: 型 2 つ（`DocFile`・`DocRow`）と、外から呼ぶ関数 6 つ（`docFile`・`docFileRow`・`docRow`・`loadAll`・`toDocTable`・`fileChecks`）。読み口 3 つ（`pathOf`・`loadFile`・`checkOf`）は DocRow の中だけで使う。
- Doc を 1 つ足す時に書く口: `docFile`（Doc の mod）と `docFileRow` か `docRow`（Res）の 2 つ。残りの 4 つは Controls・Game・DocSchemas に 1 回ずつ出るだけで、Doc を足しても触らない。
- 今の形で Doc を足す時に書く口は `DocSpec.loadOr`・`DocSpec.file`・`Resources.reloadRow` の 3 つと、Docs・build・with*・loadDocs の手書き。口の数はほぼ同じで、**減るのは直すファイルと行の数**。

## 5. B0 と B と C の比べ

| 物差し | B0（テンプレの中） | B（engine の口） | C（Go で生成） |
|---|---|---|---|
| Doc を足す時に手で書く所 | Doc の宣言 + Res の 3 行 | 同じ | JSON 1 つ（導出のある Doc は C1/C2 の弱みつき） |
| AI が読む物 | Flix だけ。テンプレに `src/doc/DocRow.flix`（約 40 行）が 1 つ増える（Doc を足す時は読まなくてよい） | Flix だけ。テンプレに増えるファイルは無い | JSON の書き方 + 生成物 + 生成器の決まり |
| 元の数 | 1 | 1 | 2（JSON と生成物。DocField の種類も Go と Flix） |
| engine のリリース | 要らない | 要る（版上げ・移行メモ） | 要る（fge の Go） |
| 直し戻しやすさ | テンプレだけ直せば戻る | engine の pub を消すには移行が要る | 生成器ごと消すには移行が要る |
| 2D と 3D | 約 40 行を 2 つのテンプレに写し、検査でバイトをそろえる（今もテンプレどうしで同じ形のファイルを写している） | 写さない | 写さない |
| rpg・hd2d | 使うなら自分のテンプレに写す | `toDocTable`・`fileChecks` だけ使える | 平らな DocSpec の Doc だけ |
| 見積もり | 約 1 日 | 1.5〜2 日 | 3〜5 日 |

### engine に入れる理由（B を選ぶなら）と、今は B0 を推す理由

engine に入れる理由は 2 つある。1 つは、テンプレから作られた外のゲームは engine の版を上げても自分の `DocRow.flix` は古いままで、行の型や読み込みの直しが届かないこと（engine の口なら版上げで届く）。もう 1 つは、agents-pack の guide・wire-doc は全ゲームへ配られるので、口が engine にあれば「`DocRow.docFileRow` を引け」と書いた手順がどのゲームでも同じ物を指すこと。
一方で、今この形を使うのは game-starter 2D・3D の 2 本だけで、どちらも同じ家族のテンプレ（同じ人が同じ時に直す）。rpg・hd2d は起動の読み込みを表から作らない見込みで、`settleOn`・`mapEntry`・`unnamed` のような口は使う所が 0。engine 拡張の判断軸は汎用性で、「2 つ目の使い手（別の家族のテンプレか外のゲーム）が出たら engine へ上げる」という決まりにも合う。B0 は B と同じ名前・同じ閉じた型で書くので、後から B にしても捨てる物は少ない。ただし置き場が DocSpec（DocFile）と Resources（行）に分かれるので、テンプレの直しは mod 名の置き換え 1 つでは済まない（3 節 B の対応表。2D 約 12 か所・3D 約 14 か所）。
だから**今は B0**。B へ上げる条件は、誰が見ても起きたと分かる形で次の 3 つ:
1. game-starter 2D・3D 以外の `src/`（別の家族のテンプレ・`make new-game` で作ったゲームの直しの PR）に、`DocRow.flix` と同じ形の表（`loadAll`・`toDocTable` を持つ mod）が置かれた時。
2. 2D と 3D で行の型を変えたくなり、「DocRow.flix がバイトで同じ」の検査を外すか例外を足したくなった時。
3. agent-eval の「Doc を 1 つ足して」のお題で、別のテンプレに DocRow.flix を写す手が出た時。

## 6. 推し

**案 B0**（テンプレの中に行の表を置く。engine は直さない）。Doc を足す所が「Doc の宣言 + Res.flix の 3 行」になり、読み込みの 2 重書き（loadDocs と docTable）と DocSchemas の足し忘れが型の上で消える。

Flix の型で無理な所（正直に）:

- Res の欄・既定値・`{ x = d | r }` の 3 行は消せない。record の欄を名前で回す手段・型から既定値を作る手段が無いため。Doc を `Map[String, Object]` に入れれば 1 行にできるが、型が消えて `res#game` が読めなくなるので取らない。
- 行の `load` は record に入れる以上 `\ Fs.FileRead` に固定する（`\ ef` で受けても List に並べた時点で 1 つにそろう。`DocTable.Entry` も同じ）。3D の hero のように `IO` が要る物は表に載せず defaults の引数にする。
- 2D・3D の loader（`PxSpriteDoc.load`・`ShaderJson.loadOr`・`PlacesDoc.load`）はどれも `\ Fs.FileRead` ちょうどなので、効果の型を合わせる工夫は要らない。spike（30 分・2D のテストに 1 本）で確かめるのは「enum の tag（`Doc.Doc`）を `wrap` に関数として渡せるか」と「`PxSpriteDoc.load` のような名前付きの def をそのまま `load` に渡せるか」の 2 つだけ。通らなければ lambda で包む形（`r -> Doc.Doc(r)`・`p -> PxSpriteDoc.load(p)`）に固定する。closure の欄は 2 節の通り `let f = r#load; f(…)` で呼ぶ。

## 7. 段（実装する時）

0. 段 0（済。下の結果）: 書き換える所と make-private の候補を索引で引く。実装の時は索引を作り直してから同じ表をもう一度引き、増えた呼び手が無いかだけ見る（java は同時 1 本の決まりで）。
1. spike（30 分）: enum の tag を `wrap` に渡す形と、名前付きの def を `load` に渡す形を、2D のテストに 1 本で確かめる。
2. 2D に `src/doc/DocRow.flix` を足し、Res・Controls・Game・src/doc/*・DocSchemas・TestRules・TestGame を書き換える。
3. **pub を外す**: テンプレの lint の pub-no-caller に引っかかる pub を `bin/fge refactor usages --unused` で洗い出し、`bin/fge refactor make-private <Mod.名前>` で外す（allowIn は足さない）。段 0 の結果から決まる候補:
   - 2D で private にする: `GameDoc.spec`・`KeysDoc.spec`（今の外の呼び手は DocSchemas だけ → 消える）・`ThemeDoc.spec`（残る呼び手は同じ mod の `colorOf`）・`Res.withTheme`・`Res.spritePath`・`Res.shaderPath`（今の外の呼び手は Controls だけ → Res の中だけになる）。
   - 2D で消す（呼び手が 0 になる）: `GameDoc.loadOr`・`KeysDoc.loadOr`・`ThemeDoc.loadOr`・`GameDoc.path`・`KeysDoc.path`・`ThemeDoc.path`（外の呼び手は Controls・DocSchemas だけ）・`Res.withGame`・`withKeys`・`withShader`（Controls.docTable だけ）。
   - 2D で pub のまま: `Res.withSprites`（TestHero）・各 `*Doc.defaults`（TestRules・Res.defaults）・各 `*Doc.rec`（View・World・Controls・FlowVideo・TestHero）。
   - 3D で private にする: `GameDoc.spec`・`KeysDoc.spec`・`LookDoc.spec`・`WalkDoc.spec`・`Res.withLook`。
   - 3D で消す: `GameDoc`・`KeysDoc`・`LookDoc`・`WalkDoc` の `loadOr` と `path`・`Res.withGame`・`withKeys`・`withWalk`・`withPlaces`。
   - 3D で pub のまま: `PlacesDoc.load`・`PlacesDoc.path`（TestStarts）・`WalkDoc.rec`（Res.walkOf・TestRules）・各 `*Doc.defaults`。
   - `DocRow.docFile`・`docFileRow`・`docRow`・`loadAll`・`toDocTable`・`fileChecks` は Doc の mod・Res・Controls・Game・DocSchemas が呼ぶので外れない。
4. 3D に同じ物を写す（`DocRow.flix` は 2D とバイトで同じ）。そろえる検査（3 節 B0 の下）を engine の `make lint` に 1 本足す。
5. 文書（下の 8）と agent-eval。
6. 検証（下の 9）。

## 8. 壊れる所・直す所

- **engine**: B0 では直さない。B を選ぶ時だけ `src/engine_world/DocSpec.flix`・`src/engine_world/Resources.flix` と `engine_world/test/TestResources.flix`・`TestDocSpec.flix`。既存の `Resources.reloadRow`・`reloadUnnamedRow`・`DocSpec.file` は残す。
- **テンプレ（game-starter 2D・3D だけ）**: 段 2〜4 の通り。`lint/rules.flix` は直さない（module-cycle は Res → DocRow・Doc の mod で増えない。DocRow は Res も World も使わない。`pub-no-caller` の allowIn は `DocSchemas.write` のまま）。
- **private のテンプレ（rpg・hd2d・retro3d・tidepool など）**: 直さない。今の口のままで壊れない。
- **Studio**: `editor.resources[]` の id と `docRows` の docId は今と同じ字。schema の置き場も同じ。doc-schema の task の入口（`DocSchemas.write`）も同じ名前なので project.json は直さない。
- **文書**（古い形のゲーム向けに「`Res.docRows` が無いゲームは今の手順のまま」を残し、2 通りを並べる）:
  - `agents-pack/skills/wire-doc/SKILL.md` の手順 0・3（Res の欄と with* と docTable、DocSchemas.files に 1 行）
  - `agents-pack/skills/quality-assurance/SKILL.md` と `.claude/skills/quality-assurance/SKILL.md` の 40 行あたり（`DocSchemas.files()` へ 1 行足す）
  - `.claude/skills/doc-design/SKILL.md` の 81 行あたり（`DocSchemas.files()` に 1 行足すだけ）
  - `agents-pack/AGENTS.core.md` の 71 行（読み直しは `Resources.reloadRow`）
  - `docs/doc-conventions.md` の 39・194・211 行あたり（`Controls.docTable` の `Resources.reloadRow`）
  - `docs/startup.md` の 24 行（`loadDocs(): Res.Docs` の例。LoadProgress の例なので型だけ直すか、古い形のままと断る）
  - `docs/shader-doc.md` の 16 行（`Controls.docTable` に reloadRow を足す。手本は tidepool なので「game-starter では Res.docRows に docRow を 1 行」を並べる）
  - `docs/flix-conventions.md` の 82 行（Doc を読み直すのは `Controls.docTable` の `Resources.reloadRow` だけ）
  - fge guide の Doc の行・`docs/module-index.md`（B の時だけ `docs/api-digest`）
  - `go/internal/recordwrap/world_test.go` の 32 行の `Res.Docs`: world-resource の検査の fixture（「World に Doc を置くな」を確かめる入力）で、テンプレの型を指していないので直さない。実装の時に fixture であることを確かめる。
- **移行メモ**: B0 は engine の版が変わらないので移行メモは要らない（テンプレの README・AGENTS.local の手順を直す）。B の時は `docs/migrations/<次の版>.md` に「外のゲームは直さなくてよい」と対応表。
- **agent-eval**: 「Doc を 1 つ足して」のお題を、新しい形（docRows あり）と古い形の両方で回す。

## 9. 検証

1. テンプレ: `TestDocs`（checkFiles が Nil）・`bin/fge task doc-schema` の後に `git diff assets/*.schema.json` が空・`make test-<テンプレ>`。
2. DocRow のテスト（2D の test にだけ 3 本。3D は DocRow.flix がバイトで同じことを検査が見るので置かない。期待値は Doc の既定値から）: loadAll が並びの順に掛けること・toDocTable の行の docId と path が docRows と同じこと・fileChecks が docFileRow の行だけを出すこと。
3. 絵: reference-check（全場面バイト一致。Res の作り方が替わるだけなので画素の差は出ないはず。出たら入れる前に止めて報告）。
4. 起動時間: 2D・3D で前後を 1 回ずつ測る（行の順を守っていれば重い生成は 1 回）。
5. 保存即反映と F1: 窓で `mygame.theme.json` を保存してアトラスが替わる・F1 の一括の後の Res が前後で同じ・Studio の「表示中」が前後で同じ（debug/active-docs.json を比べる）。
6. agent-eval: 「Doc を 1 つ足して」で、直したファイルの数と手数が減ることを見る。

## 10. 見積もり

| 案 | engine | テンプレ 2D・3D | 文書・agent-eval | 検証 | 計 |
|---|---|---|---|---|---|
| A | 0.3 日 | 0.3 日 | 0.2 日 | 0.2 日 | 約 1 日（推さない） |
| **B0** | そろえる検査 1 本 0.1 日 | 0.5 日（spike・make-private 込み） | 0.3 日 | 0.3 日 | **約 1.2 日** |
| B | 0.5 日 | 0.5 日 | 0.3 日 + 移行メモ | 0.5 日 | 1.5〜2 日 |
| C | Go 生成器・検査・forbid 2 日 + B の口 | 0.5 日 | 0.5 日 | 0.5 日 | 3〜5 日 |

B0 から B へ上げる時の追い足しは約 1〜1.5 日（engine の DocSpec・Resources へ分けて移す・テストを engine へ・移行メモ・テンプレの 2D 約 12 か所・3D 約 14 か所の置き換え・DocRow.flix とそろえる検査を消す）。C は B0・B の上に載せれば生成物が小さくなる（生成するのは Doc の .flix と行 1 行）ので、入れるなら B0 の後に agent-eval の手数を見て決める。

## 11. 人へ聞く問い（1 つ）

**B0（まずテンプレの中）でよいか、初めから B（engine の口）にするか**。
- B0: 2D・3D に同じ `src/doc/DocRow.flix`（約 40 行）を置き、engine の `make lint` の検査でバイトをそろえる（テンプレどうしの写しが 1 つ増える）。engine のリリースは要らない。上げる条件は 5 節の 3 つ。推しはこちら。
- B: engine の `DocSpec` に `DocFile` と口 4 つ、`Resources` に `DocRow` と口 5 つを足す（名前は `DocSpec.DocFile`・`docFile`・`Resources.DocRow`・`docFileRow`・`docRow`・`loadAll`・`toDocTable`・`fileChecks`）。テンプレに写しは増えないが、engine のリリースと移行メモが要る。

決めてあって聞かない物: 口を最小にする（settle・ReloadOn・名乗らない行は持たせない。持たせる時は ReloadOn を関数でなく欄で持つ）・`Controls.loadDocs` の名前は残す。
担当が実装の時に決める物: spike の 2 つ・`recordwrap/world_test.go` が fixture か・editor.resources と docId の照らしを TestDocs に足すか（Go の doc-shape と重ならないかを調べてから）・案 C を足すか（B0 の後の agent-eval で）・そろえる検査を既存のどの検査の表に足すか。
