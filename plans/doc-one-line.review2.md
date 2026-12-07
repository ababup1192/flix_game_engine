# doc-one-line 計画のレビュー 2（第 2 版の採点）

対象: `plans/doc-one-line.md`（第 2 版・推し B0）。コードは直していない・java / make / flix / go は回していない。

## 点数: 84 / 100

第 1 レビューの 6 点はどれも本文で受けており、B0 を推しに替えた判断も決まり（engine 拡張は汎用性で決める・2 つ目の使い手が出てから）に合う。
減点は「テンプレの呼び手を引けていない（洗い出しが計画の記憶に頼っている）」「2D・3D の DocRow.flix をそろえる仕組みが無く、B へ上げる条件が観測できない」「DocFile の形が 2 節と B0 のコードで食い違い、B へ上げる時の手数の見積もりが甘い」の 3 つ。

### 確かめられなかった物（先に書く）

テンプレ（`templates/game-starter`）の refactor の索引が壊れている（`build/refactor/spans-resolved.fail`: `src/ThemeDoc.flix:43 Undefined name 'DocSpec.colorOf'` — src/doc/ へ移す前の古い状態で止まっている）。`--cached` では引けず、決まりにより grep・Read で代えていない。
だから観点 3・4 のテンプレ側（Res・Controls・src/doc/*・DocSchemas・dev/*・test/* の実物）は計画の書いた形を前提に見た。engine 側の口（`Resources.reloadRow`・`DocSpec.loadOr`・`DocSpec.file`・`DocSpec.Spec`・`DocTable.Entry`・`PxSpriteDoc.load`・`ShaderJson.loadOr`・`PxSpriteAtlas.bake`・`App.withDocTable`）は `show --cached` で本文を見た。

## 1. 第 1 レビューの 6 点

| # | 中身 | 判定 | 根拠 |
|---|---|---|---|
| 1 | B0 と比べる・engine に入れる理由を 1 段落 | 直った | 3 節に案 B0、5 節に比べの表と「engine に入れる理由（2 つ）と今は B0 を推す理由」。 |
| 2 | Asset を改名 | 直った | `DocFile`・`docFile`・`docFileRow`。engine の search で `DocFile`・`docRow`・`docTableOf`・`schemaFiles` は 0 件（衝突なし）。 |
| 3 | loadAll の意味 | 直った | 「全行を並びの順に 1 回ずつ。ReloadOn は見ない。後で足す時は関数でなく欄で持つ」。筋が通っている。 |
| 4 | 口を最小に | 直った | settleOn・mapEntry・unnamed・defaultsOf を入れないと明記。B の L4 の通し方も書いた。 |
| 5 | pub-no-caller で外れる pub と make-private の段 | ほぼ直った | 段 3 に候補と手順。ただし候補は「今見えている物」で、索引で引いた結果ではない（必ず直す 1 と同じ根）。 |
| 6 | 文書の漏れ | 直った | 8 節に 7 つ足した。world_test.go は fixture と見て直さない、を実装時に確かめる、で妥当。 |

第 1 レビューの「気になる点」1（path を 1 回だけ渡す）・3（TestGame の書き方）・5（2 通りの手順）・6（rule-to-view との関係）も取り込まれている。

## 2. B0 を推しにした判断と、B へ上げる条件

判断は妥当。使い手は game-starter 2D・3D の 1 家族だけで、rpg・hd2d は起動の読み込みを表から作らない見込み。engine の版上げ・移行メモが要らず、戻すのもテンプレだけで済む。
「engine に入れる理由」2 つ（外のゲームの DocRow.flix は版上げで直らない・agents-pack の手順がどのゲームでも同じ物を指す）も正直に書けている。

弱いのは上げる条件:

- 「rpg・hd2d・外のゲームのどれかが同じ表を写したくなった時」は誰がいつ気づくかが無い。観測できる形にする（例: game-starter 以外の `src/` に `DocRow.flix` と同じ形の物が置かれた時・agent-eval のお題で別のテンプレに写す手が出た時）。
- 「2D と 3D の DocRow.flix が食い違い始めた時」は、段 4 の「バイトで同じに保つ」を止める検査が無いので、食い違いは黙って起きる。条件を観測するにも、そろえる検査が要る（必ず直す 2）。

## 3. B0 の約 35 行は既存の口で書けるか

engine の本文と照らすと、型・エフェクトはおおむね合う。

- `Resources.reloadRow(docId, path, reload: res -> res \ Fs.FileRead, settle: (res, w) -> w): DocTable.Entry[With[res, w]]` — `docTableOf` の `row#load` と `(_, w) -> w` がそのまま入る。戻りの `w` が戻り値だけに出るのも問題ない。
- `DocSpec.loadOr(spec: Spec[r], seed: r, path): r \ Fs.FileRead`・`DocSpec.file(spec, seed, docPath, schemaPath): FileCheck`（純粋）— `docFile` の中身はこの 2 つで書ける。`check` を `docFile` を呼んだ時に作るのも純粋なので可。
- `DocSpec.checkFiles(List[FileCheck])`・`writeSchemas(List[FileCheck])` — `schemaFiles` の戻りの型と合う。
- `PxSpriteDoc.load(p): Doc \ Fs.FileRead`・`ShaderJson.loadOr(fallback, path): Spec \ Fs.FileRead` はどちらも `\ Fs.FileRead` ちょうどなので、2D の `docRow` に渡すのに subeffecting は要らない。spike で確かめるべきなのは「純粋な loader（3D の `PlacesDoc.load` が純粋なら）」と「enum の tag を `wrap` に渡す形」の 2 つに絞れる。
- `PxSpriteAtlas.bake` は純粋なので、`withTheme`・`withSprites` を純粋な `set: (d, res) -> res` に渡せる（テンプレ側の `bakeAtlas` が他の効果を持たなければ）。
- `use fge::{DocSpec, DocTable, Resources}` は `docs/flix-conventions.md` 267 行・`docs/headless-render-recipe.md` の書き方と同じで正しい。

足りない口は無い。ただし次の 2 つはコードの書き方の食い違い:

- `docFileRow` の `res -> set(f#load(), res)` は欄の関数をその場で呼んでいるが、`loadAll` は `{ let f = row#load; f(acc) }` と分けて書いている（engine の `App.withDocTable` も分けて書く）。どちらかにそろえる（`f#load()` が通るかを spike に入れるか、`let` で分ける形に固定）。
- `*Doc.loadOr` が `DocSpec.loadOr` を包むだけでなく後処理をしている Doc（計画 C 節が挙げる KeysDoc の「空なら既定」など）は、その後処理を `wrap` に入れないと読み込みの結果が変わる。`wrap: r -> d` は一般の関数なので入れられるが、計画には書かれていない（必ず直す 1 に含める）。

## 4. 「7〜8 か所 → 3 行」の数え方

計画の 1 節の表（Docs・Res・build・withX・loadDocs・docTable・DocSchemas・TestRules の 8 か所・4 ファイル、＋ Doc の mod・project.json・assets の JSON は前後で共通）と、4 節の後の形（Doc の mod ＋ Res.flix の 3 行 ＋ 共通の物）の数え方は、前後で同じ物差しで数えていて正しい。
「約 10 行」の内訳で with* を 2 行と数えている所は、def 1 つ（宣言と本文で 2 行）の意味だと 1 行書き添える。

ただし索引が壊れていて自分でテンプレを数え直せなかった。特に「後の形」で直す所が本当に Res.flix だけかは、`Res.Docs`・`Res.build`・`*Doc.loadOr`・`*Doc.path` を使う所が計画の挙げた物（Controls・Game・DocSchemas・TestRules・TestGame・FlowVideo・3D の TestLevel）だけか次第。`src/dev/Shots`・`Starts`・`E2e`・`render/*`・`test/TestStarts`・`TestHero` に Docs の直書きや `Res.build` があれば、書き換えの段に漏れる（Doc を足す手数の主張には効かないが、移行の段の見積もりに効く）。

## 5. 名前

| 名前 | 所見 |
|---|---|
| `DocFile` / `docFile` | 良い。engine の asset と重ならず、「置き場の決まった Doc のファイルの宣言」と読める。 |
| `docFileRow` / `docRow` | 通じる。ただ違い（schema に載るか）が名前から読めないので、doc コメントの 1 行目に書く。 |
| `loadAll` | `load*` = 外から取る・失敗しうる、に合う。engine の `DocTable.reloadAll`（F1）と字が近いが意味の区別は付く。 |
| `docTableOf` | `*Of` は engine で「欄を取り出す」（`colorOf`・`pathOf`）に使われている。行の列から DocTable を作り直すので、動詞の表の `to*` に合わせて `toDocTable` が良い。 |
| `schemaFiles` | 返すのは schema のファイルでなく `FileCheck`（Doc と schema の組）。`fileChecks` の方が型と合い、`DocSchemas.files` とも字が重ならない。 |
| mod `DocRow` と型 `Row` | mod に `DocFile` も同居するので「行」だけの名前は少し狭い。B では型が `Resources.DocRow` になり名前が変わる（下の必ず直す 3）。 |
| `Controls.loadDocs`（残す） | 返す物が `Res.Res` になるのに名前が Docs のまま。呼ぶ 8 か所を直さない利点は分かるが、`bin/fge refactor rename` で `loadRes` へ機械的に替えられるなら替える。残すなら理由を 1 行。 |

## 6. 人へ聞く 3 問

- 問い 1（B0 か B か）: 人が決めるべき物。engine 拡張は相談が要る、という決まりにも合う。
- 問い 2（B の時の名前）: B を選んだ時だけ要る。問い 1 の B の選び肢の中に入れる形に畳む。
- 問い 3（口を最小に）: 計画自身がもう決めていて（4 節・5 節）、第 1 レビューも「後回しで閉じる」と言った。人へ聞く物ではない。消す。
- 足すとよい問い: B0 では同じ 35 行が 2D・3D の 2 ファイルに並ぶ（とそろえる検査）。テンプレどうしの写しを増やしてよいかは人の好みに関わるので、問い 1 の B0 の選び肢に添える。

## 必ず直す点（3 つ）

1. **書き換える所を索引で引いてから段を書く**。テンプレの refactor の索引は今壊れている（古い `src/ThemeDoc.flix` で止まっている）。段 1 の前に「段 0: テンプレで `bin/fge refactor index`（java は同時 1 本の決まりで）→ `usages Res.Docs`・`usages Res.build`・`usages Controls.docTable`・各 `*Doc.loadOr`・`*Doc.path` の `--callers` を 2D・3D で取り、計画 4 節の書き換えの一覧と段 3 の make-private の候補を、その結果で差し替える」を足す。あわせて「`*Doc.loadOr` に `DocSpec.loadOr` 以外の後処理がある Doc は、その後処理を `docFile` の `wrap` に入れる」を 4 節に書く（無ければ無いと書く）。
2. **2D と 3D の `DocRow.flix` をそろえる検査を入れ、B へ上げる条件を観測できる形にする**。例: engine の `make lint` か templates の検査に「`templates/game-starter/src/doc/DocRow.flix` と `templates/game-starter-3d/src/doc/DocRow.flix` がバイトで同じ」を 1 本。上げる条件は「game-starter 以外（別の家族のテンプレ・外のゲーム）の src に同じ形の表が置かれた時」「そろえる検査を外したくなった時（2D と 3D で行の型を変えたくなった時）」のように、誰が見ても起きたと分かる形に書き直す。
3. **DocFile の形を 1 つに決め、B へ上げる時の手数を正しく書く**。2 節は DocFile を 4 つの口（`docFile`・`pathOf`・`loadFile`・`checkOf`）で読む閉じた型として書き、B0 のコードは record の欄（`f#path`・`f#load`・`f#check`）を直に読み、包むかは「実装の時に決める」としている。B へ上げる時は型の名前（`DocRow.Row` → `Resources.DocRow`、`DocRow.DocFile` → `DocSpec.DocFile`）と置き場（docFile は DocSpec へ・行は Resources へ）が分かれるので、「`DocRow.` を `Resources.`・`DocSpec.` へ置き換えるだけ」は正しくない。B0 でも `docs/flix-conventions.md` の「非 pub の enum + pub type alias」と読み口 3 つで書く（B と同じ名前の口をそろえる）と今決めるか、置き換えの対応表（名前ごとに移る先）を 5 節に書く。あわせて `f#load()` と `let f = row#load; f(acc)` の書き方をそろえる。

## 直すと良い点

- spike の中身を絞る: 2D の `PxSpriteDoc.load`・`ShaderJson.loadOr` は `\ Fs.FileRead` ちょうどなので subeffecting は要らない。確かめるのは「純粋な loader を渡す形（3D の PlacesDoc.load が純粋なら）」「enum の tag を wrap に渡す形」「`f#load()` の呼び方」。
- 名前: `docTableOf` → `toDocTable`、`schemaFiles` → `fileChecks`。`Controls.loadDocs` は `loadRes` へ rename するか、残す理由を 1 行。`docRow` と `docFileRow` の違いを doc コメントの 1 行目に。
- `src/doc/` は直前のコミット（f560efe9c）で「Doc の宣言」の置き場にしたばかり。DocRow は宣言ではなく配線なので、ここに置く理由（Doc の mod から呼ばれる・Res より下の段）を 1 行書く。
- 「約 10 行」の内訳の with* 2 行の数え方を 1 行で説明する。
- 人への問いを 1 問（＋B の時の名前を選び肢の中に）へ畳み、問い 3 を消す。B0 の選び肢に「2D・3D に同じファイルを置き、検査でそろえる」を添える。
- 検証 2 の DocRow のテストは 2D・3D の両方に置くか、片方だけにして「バイト一致の検査があるので片方で足りる」と書く。

## 推しの案への賛否

B0 に賛成。必ず直す 3 点は実装を止めるほどではないが、1 は段の前提（何を書き換えるか）、2 は B0 を選ぶ根拠（後で上げられる）、3 は B0→B の見積もりに効くので、実装の前に直す。直せば 90 点前後。
