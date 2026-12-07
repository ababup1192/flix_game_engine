# 部品とゲームの約束を record の row polymorphism で書く計画（第 3 版）

状態: 計画のみ（コンパイル・実行は試していない。下の Flix の例は全部「未確認」）。
元: 人の発想「World はただのデータなので疎結合が得意そう」。比べる相手は `plans/engine-skeleton-recipes.md` §4 の試作
（`~/cmp/skel0/addons/{water,sunset-sky}`・`~/cmp/skel0/tools/fge-addon.py`・`~/cmp/skel0/tpl/game-starter-3d/src/Addons.flix`）。

## 第 3 版・review2（85 点）への対応表

| 指摘 | 直し | 場所 |
|---|---|---|
| must 1 段 3 に生成器と呼び手の直し・混在時の移り方が無い | 段 3 に直す 3 か所（`tools/fge-addon.py` の reloadRows の組み立て・生成側のシグネチャ・`Controls.flix:39`）を書いた。移り方は「**全部品を一度に替える**（生成器は 1 つの形だけを出す）」に決め、理由と「戻す所」も列べた | §5 段 3 |
| should 1 結合が 2 つ（`addons` と自分の欄名）・得が小さい | §3 の「部品が知る骨組みの名前」を 2 つに直し、得を 1 行で書いた。段 3 の既定は **get/set を残す**（row 版は試すだけ・得が出た時だけ採る） | §0・§2・§3・§5 段 3 |
| should 2 段 2 の例（water は `step` を持たない） | 例を `step` を持つ部品の形に直し、試しの部品 `ctx-probe` で作る | §5 段 2 |
| should 3 2 部品は ctx を読まず止まる場所を確かめられない | 段 2 に ctx を読む試しの部品 `ctx-probe` を 1 つ作り、Ctx の欄を消して止まる場所を見る手を足した | §5 段 2 |
| should 4 字の検査は `Addon.Ctx` だけ | 段 4 に「`Addon.Ctx` の語だけ（`Addon.C` の前方一致にしない。`Addon.Cmd` は正しい名前）」を明記 | §5 段 4 |
| should 5 見積の表の行数 | §4 の表は 13 行なので見積も 13 行に | §8 |

## 第 2 版・review1（74 点）への対応表

| 指摘 | 直し | 場所 |
|---|---|---|
| must 1 口の範囲（sky・light・environment・post も ctx を受ける） | R'-ctx の範囲を「ctx を受ける口 7 つ全部の ctx 引数」と「reloadRows」に。`x`（Sky3d など閉じた型）の引数だけ row にしない、と書き分け | §0・§2・§7 |
| must 2 ctx を読まない部品の型 | 読まない口は**ただの型変数 `_ctx: c`**で受ける、を決めに。`{ | r }` と `c` の両方を段 1 で試す | §2 案 R'-ctx・§4・§5 |
| must 3 reloadRows の入れ子 row | 本命を `With[{ addons = { water = Res | r2 } | r }, w]` に。部品が `addons` を 1 つ知る結合を §3 に。get/set が module-cycle を避ける理由と、row 版が cycle にならない確かめ | §2 案 R'-ctx・§3・§5 段 3 |
| must 4 エラーが出るファイル | 段 1 に「Ctx の欄を 1 つ消し、エラーがどのファイルに出るか」を追加。生成物に出る時の案内も | §3・§5 段 1 |
| should 1 alias の row 引数・型変数名・テストの小さい ctx | 段 1 の表に 3 行・手本の型変数名を `c`・`rest` に・利点の表にテスト | §3・§4 |
| should 2 `+x`・`-x` | 段 1 から外し「0.80 で通るか 1 行」に | §4 |
| should 3 `Addon.Ctx` が出たら知らせる | `addon check` に字の検査 1 行（Python・engine の lint ではない）を足すと決めた | §5 段 4 |
| should 4 8 部品の試作 | 「water を名前だけ変えて 8 つ写す」と書き、手間を見積に | §4・§8 |
| should 5 案 0 のエラー文 | 段 1 で案 0 のエラー文も 1 つ並べる | §5 段 1 |
| should 6 probes・drives | flow の語彙は skeleton 計画 §4 の「口の一覧」に入らない、と指す | §2 |

## 0. 結論（先に）

- **勧め: 案 R'-ctx。** 部品の ctx を受ける口 **7 つ全部**（`step`・`instances`・`draws`・`sky`・`light`・`environment`・`post`）の **ctx 引数**を row にする。`reloadRows` の get/set は既定で残す（row 化は段 3 で試し、得が出た時だけ採る）。
  読む欄だけを型で宣言し（読まない口は型変数）、骨組みは今まで通り完全な Ctx record を渡す。骨組みが欄を足しても部品は壊れず、欄を消せば**それを読む部品**だけが止まる（止まる場所は §3）。
  `x`（`Sky3d`・`Light3d` など engine の閉じた型の引数と戻り値）は row にしない。
- **案 R（部品が World を直に読み書き）は今は採らない。** (1) State の置き場が World の欄名で結合する、(2) 生成ファイルが World の型を組む羽目になる、(3) 既存の lint とぶつかる。
- **案 0 は捨てない。** `textures`・`load`・`init` は World も ctx も受けず row の出番が無い。
- engine 拡張は要らない（骨組みの `Addon.Ctx`・生成器・部品側の型だけ）。lint の調整が要るのは案 R のみ。

## 1. 今の試作の形（比べる土台）

- 部品の口 8 つ（2 部品が実際に使う）: `init`・`load`・`sky`・`light`・`environment`・`instances`・`textures`・`reloadRows`。
  `step`・`draws`・`post`・`docFiles` は 2 部品とも持たない（生成器は KNOWN_HOOKS に持つ）。
- **ctx を第 1 引数に受ける口は 7 つ**: `step`・`instances`・`draws`・`sky`・`light`・`environment`・`post`。試作でも `SunsetSky.sky/light/environment` は `_ctx: Addon.Ctx` を持つ。
  つまり sunset-sky は ctx を読まないのに `Addon.Ctx` の形に結合している（欄を消すと壊れる）。
- 骨組みが固定の `Addon.Ctx = { t, dt, feet, yaw }` を渡す。使わない口は `_ctx` で受ける。
- 部品の状態は `Addons.State`（生成した record）が World の `addons` 欄に入る。部品は World の他の欄を知らない。
- 命令は `Addon.Cmd`（`Warp(place)` 1 つ）。
- `reloadRows(get: r -> Res, set: (Res, r) -> r)`: 生成ファイルが組んだ取り出す関数と書き込む関数の組。骨組みの `Res.Res = { walk, places, ground, addons = Addons.Res }` の中の部品の欄へ `rs -> get(rs)#water` で辿る。
  **この get/set は module-cycle を避けるためにある**（生成器のコメント: 部品が骨組みの Res・World を名指すと `Addons` ↔ `Res` が互いを指す）。row 版でもこの性質は守る（§3・段 3）。

## 2. 案

### 案 0: 今のまま（固定 Ctx ＋ Cmd）

```flix
pub def instances(_ctx: Addon.Ctx, res: Res, _s: State): List[Scene3d.Instance3d] = ...
pub def step(ctx: Addon.Ctx, res: Res, s: State): (State, List[Addon.Cmd]) = ...
```

- 疎結合: World は知らないが `Addon.Ctx` に結合する（欄を消すと**読まない部品も**壊れる）。
- 型エラー: alias の名前で読める…と見込むが、Flix が alias を展開して record を出す場合がある（未確認。段 1 で 1 つ出して並べる）。
- 弱み: 「どの欄を読むか」が型に出ない。

### 案 R: 部品が World を直に読み書き（row）— 採らない

```flix
pub def step(w: { hp = Int32, regen = Int32 | r }): { hp = Int32, regen = Int32 | r } =
    { hp = w#hp + w#regen | w }
```

- 結合が「欄の名前と型」へ移る。同じ欄を 2 部品が同じ型で書くと黙って共有になり、順番が結果を決める。
- State の置き場が決まらない（欄を足す形なら World の型が部品の数で変わり、生成物が型を丸ごと字で組む。`addons` 1 欄へ詰めるなら案 0 と同じ）。
- 型 alias は **2 つの row をつなぐ（concat）が無い**見込み（row の引数を持つ alias は書ける見込み。段 1 で確かめる）。だから World の型を合成して名前を付けられない。
- lint: `world-fields`（欄が増える）・`record-wrap`（閉じた enum は row を受けない）・画面 enum の payload（閉じた型）とぶつかる。
- 閉じる根拠はこの 3 つで足りる。`{ +x = … | r }`・`{ -x | r }`（Flix の Records の章に extension / restriction として載る）が 0.80 で通るかは、段 1 で 1 行だけ見る。

### 案 R'-ctx（勧め）: ctx は row で読む・書くのは自分の State と Cmd だけ

**範囲は 7 つの口の ctx 引数と reloadRows。** `x`（`Sky3d` などの閉じた型）は row にしない。

```flix
// 読む欄がある口: 読む欄だけを型で宣言（型変数名は c・rest。Region の r と衝突させない）
pub def step(ctx: { dt = Float64, feet = Vec3.Vec3 | c }, res: Res, s: State): (State, List[Addon.Cmd]) =
    (advance(ctx#dt, s), Nil)

// ctx を読まない口: 欄を宣言せず、ただの型変数で受ける（読まないものを要る欄として書かない）
pub def instances(_ctx: c, res: Res, _s: State): List[Scene3d.Instance3d] = ...
pub def sky(_ctx: c, _res: Res, _s: State, x: Sky3d.Sky): Sky3d.Sky = x
```

- **読まない口は `_ctx: c`（型変数）が決め**。`{ | r }` は `{}` が書けない落とし穴と同じで書けない見込み。段 1 で `{ | r }` と `c` の両方を試し、通る方を手本にする。
- 骨組み（生成ファイル）は完全な `Ctx` record を渡す。生成ファイルは**変わらない**（ctx_params の型を変えない）。部品側の型だけ変わる。

`reloadRows` の row 化（**既定は採らない**。得は引数 2 つが消えるだけで、結合は 2 つ増える。段 3 で試し、得が見えた時だけ採る）:

```flix
// 今: 生成ファイルが取り出しと書き込みを組む
pub def reloadRows(get: r -> Res, set: (Res, r) -> r): List[DocTable.Entry[Resources.With[r, w]]] = ...

// 本命: 骨組みの Res の形（addons の中に water）をそのまま型に書く入れ子 row（未確認）
pub def reloadRows(): List[DocTable.Entry[Resources.With[{ addons = { water = Res | c2 } | c1 }, w]]] =
    Resources.reloadRow("water", path(),
        rs -> { addons = { water = withSettings(Water3d.loadOr(path()), rs#addons#water) | rs#addons } | rs },
        (_, w) -> w) :: Nil
```

- 部品が「骨組みの Res の一番上に `addons` 欄がある」ことと、**自分の欄名 `water` を字で持つ**ことの 2 つを知る（欄名は生成器が `camel(フォルダ名)` で決める物で、`sunset-sky` → `sunsetSky`。今は欄名を知るのは生成器だけで、部品は get/set で名前を知らずに済む）。フォルダ名を変えると生成物で型エラーになる。得は引数 2 つが消えることと、テストで res を組みやすくなる（かもしれない）ことだけ。**`{ water = Res | r }` を res の一番上に置く形は実物と合わない**ので採らない。
- 条件: 骨組みの Res が record で見えていること（enum で包まれていれば使えない）。
- 入れ子 row が読みにくい・得が小さければ採らず、get/set を残す（これが既定。段 3 で決める）。
- `Resources.With[res, w]` は型変数なので row をそのまま受ける（`reloadRow(docId, path, reload: res -> res \ Fs.FileRead, settle: (res, w) -> w)`）。engine の変更は要らない見込み。
- `probes`・`drives` の `get: w -> (Res, State)` も同じ形で置き換えられるが、flow の語彙は `engine-skeleton-recipes.md` §4 の口の一覧（8 口）に入っていないので後回し。

## 3. 観点ごとの比べ

| 観点 | 案 0 | 案 R | 案 R'-ctx（勧め） |
|---|---|---|---|
| 疎結合（World の他の欄を知らない） | 成り立つ | 見かけは最も疎。欄の名前と型に結合が移る | 成り立つ。ctx は読む欄だけ |
| Ctx の欄を消した時 | 全部品が壊れる | — | **読む部品だけ**壊れる |
| 型エラーが出る場所 | 生成物の呼び出し | World が大きく長い | **生成 `Addons.flix` の呼び出し `Addon.Water.step(ctx, …)` に出る見込み**（部品側でなく「手で直さない」生成物）。段 1 で行と欄名の出方を確かめる |
| 部品どうしの依存 | 起きない | 同じ型なら黙って共有 | 起きない |
| 生成 `src/Addons.flix` | 今の形 | World の型を字で組む | 今の形のまま |
| 既存の lint | 影響なし | 3 つと衝突 | 影響なし |
| 部品が知る骨組みの名前 | `Addon.Ctx` | World の欄すべて | ctx の欄名（読む物だけ）。reloadRows を row にした時だけ、さらに **`addons` と自分の欄名（`water` など）の 2 つ**。get/set を残せば増えない |
| テスト | Ctx の 4 欄を全部組む（`TestAddonSunsetSky.ctx()`） | — | 要る欄だけ（`{ t = 0.0 }`）で済む（可否は段 1）。Ctx の変更に強い |
| 部品の作者が覚える物 | 少ない | 多い | row の読みと型変数 |

- **エラーが生成物に出た時の案内**: guide と手本に「生成物 `Addons.flix` の行に出たら、その行が呼ぶ部品の ctx の型（読む欄）を見る」と 1 行。
- **module-cycle**: row 版の生成側 `Addons.reloadRows(): List[…With[{ addons = Res | r }, w]]`（`Res` は `Addons` 自身の部品の Res の record）が自分の `Res` しか名指さず、骨組みの `Res.Res` を名指さないので cycle にならない見込み。段 3 で `Addons` ↔ `Res` の cycle が出ないことを確かめる。

## 4. Flix で本当に書けるか（見立て・未確認）

Flix 0.80。リポが既に使っている物は record の更新 `{ x = v | s }` と「`{}` が書けない」落とし穴だけ。

| 事 | 見立て | 確かめ方（段 1） |
|---|---|---|
| `{ t = Float64 | c }` を引数に書く | 書ける見込み | 使い捨てプロジェクトで `bin/flix check` |
| **読まない口を `_ctx: c`（型変数）で受ける／`{ | r }` で受ける** | 型変数は通る・`{ | r }` は通らない見込み | 両方 |
| `w#hp` の読み・`{ hp = v | w }` の更新 | リポが使用済み | 同上 |
| row と effect の組（`\ ef`） | 別の変数なので共存 | 同上 |
| `Ctx`（alias）を row の関数へ渡す unify | 通る見込み | 同上 |
| **`type alias Reads[c: RecordRow] = { t = Float64 | c }`（alias が row の引数を持つ）** | 書けるなら部品の手本が短くなる | 同上 |
| **型変数の名前 `r` と Region の衝突** | `region` を持つ関数で `c`・`rest` なら衝突しない | `Region` を持つ関数 1 つで row 変数 `c` と併用 |
| **テストで `{ t = 0.0 }` だけ渡せるか** | 通る見込み（利点） | 同上 |
| **Ctx から欄を 1 つ消す → エラーの出る行・欄名** | 生成 `Addons.flix` の呼び出しに出る見込み | 骨組みの Ctx から `feet` を消して `check`。ファイル名・行・文面に `feet` が出るか |
| **案 0 側のエラー文** | alias 名で出るか展開されるか | 案 0 の `Addon.Ctx` から欄を消した時のエラー文を 1 つ並べる |
| 入れ子 row `{ addons = { water = Res | c2 } | c1 }` | 書けるが長いエラーの見込み | エラー文を 1 つ出して読む |
| `{ +x … }`・`{ -x | r }` | 0.80 で通るか 1 行だけ | 案 R は閉じてあるので時間は掛けない |
| 型検査の速さ | 小さな record は軽い見込み | **`water` を名前だけ変えて 8 つ写した**使い捨てで、0・2・8 部品の `check` 時間を比べる（8 部品の試作はこの写しで作る・手間は §8） |

予約語（select・project・eff・spawn・region・from・run）を例で使っていない（`Region` は型の名前としてだけ触れる）。

## 5. 段

重い処理（flix check・make・ゲーム起動）は別の担当が使っている間は流さない。着手の合図が出てから。

1. **確かめ（check だけ・使い捨て）**: §4 の表を 1 ファイルにまとめ `bin/flix check`。
   **必ず入れる 4 つ**: ① 型変数 `c` と `{ | r }` ② Ctx から欄を 1 つ消した時の**エラーのファイル・行・欄名** ③ row の引数を持つ alias ④ テストで小さい record を渡す。案 0 のエラー文も並べる。
   結果は `plans/engine-skeleton-recipes.notes.md` へ。
2. **ctx 側**: 7 つの口の ctx 引数を row／型変数にする。`water` の `instances(_ctx: c, …)`、`sunset-sky` の `sky/light/environment(_ctx: c, …)` は `_ctx: c` に替えるだけ。
   `step` を持つ部品の形（`step(ctx: { dt = Float64 | c }, res, s)`）は、下の試しの部品で作る（今の 2 部品はどちらも `step` を持たない）。生成器は ctx_params の型を変えない。
   **今の 2 部品は ctx を読まないので、Ctx の欄を消しても何も止まらない。** 止まる場所の確かめは、使い捨ての試しの部品 `ctx-probe`（`~/cmp/skel0/addons/` 直下に 1 つ。`step` で `ctx#dt`、`instances` で `ctx#feet` を読む）を足して行う。
   骨組みの Ctx から `feet` を消し、エラーが §3 の見立て（生成 `Addons.flix` の呼び出しの行・`ctx-probe` だけが止まり `water`・`sunset-sky` は通る）と合うかを見る。確かめたら `ctx-probe` は消す。
3. **reloadRows の row 化（既定は get/set を残す・試すだけ）**: 入れ子 row の版を `water` で 1 つ作り、エラー文・生成ファイルの短さ・テストの組みやすさを比べる。**`Addons` ↔ `Res` の module-cycle が出ないことを確かめる**。得が引数 2 つだけなら採らない。
   **採る時に直す 3 か所**（§2 の「生成ファイルは変わらない」は ctx 側だけの話で、reloadRows は生成器も骨組みも変わる）:
   - `tools/fge-addon.py` の reloadRows の組み立て（今は `%s.reloadRows(rs -> get(rs)#f, (a, rs) -> set({ f = a | get(rs) }, rs))` を作る）を `%s.reloadRows()` へ
   - 同じ生成器が出す生成側のシグネチャ（今は `reloadRows(get: r -> Res, set: (Res, r) -> r)`）を `reloadRows(): List[…With[{ addons = Res | r }, w]]` へ
   - 骨組みの呼び手 `Controls.flix:39` の `Addons.reloadRows(r -> r#addons, (a, r) -> { addons = a | r })` を `Addons.reloadRows()` へ（部品側 `water` の `reloadRows` も同時）
   **混ざった時の移り方は「全部品を一度に替える」に決める。** 生成器が部品ごとに形を見分ける案は、(1) 生成器に 2 つの形を出す分岐が入り、生成物の読み方も 2 通りになる、(2) 見分ける印（シグネチャの字の検査）が要り、壊れ方が静かになる、(3) 部品は数個で一度に替える手間が小さい、ので採らない。
   生成器は 1 つの形だけを出し、get/set の部品が残っていれば `addon check` が落とす。
   **戻す時に戻す所**: 生成器（上の 2 か所）・`Controls.flix:39`・`water` の `reloadRows`。段 3 の作業は 1 つの枝に閉じ、戻す時は枝ごと捨てる。
4. 手本と guide に「ctx は読む欄だけを row で宣言・読まない口は型変数」「生成物の行に出たらその行が呼ぶ部品の ctx の型を見る」を足す。
   **`addon check` に `addons/*/src` に `Addon.Ctx` が出たら知らせる 1 行**（Python の字の検査・engine の lint ではない。見る語は **`Addon.Ctx` だけ**で、`Addon.C` の前方一致にしない。`Addon.Cmd` は部品が正しく使う名前）を足す。手本と guide の行だけでは、部品が閉じた型で書いても何も止まらないため。

## 6. engine 拡張が要るか（相談の一覧）

- **要らない**: 骨組みの `Addon.Ctx`（テンプレートの 1 ファイル）・生成器・部品側の型だけ。engine の pub は増えない。
- 案 R を採る時だけ相談: ① `world-fields`・`record-wrap` の例外 ② World の型の生成。
- `addon check` の字の検査 1 行はテンプレート／ツール側（相談は要らない見込みだが、`tools/fge-addon.py` に手を入れる点は人へ一言）。

## 7. やらない事

- 部品が `App -> App` を掛ける形（engine を直さないと作れない）。
- 部品が命令を足す（`Cmd` の enum は骨組みが持つ）。
- **`x` の引数（`Sky3d`・`Light3d` など engine の閉じた型の入力と戻り値）の row 化**。sky・light・environment・post の **ctx 引数は row 化する**が、`x -> x` の `x` は閉じた型を直に受けるので row にする意味が無い。

## 8. 見積（実時間）

| 段 | 内容 | 時間 |
|---|---|---|
| 1 | 確かめ（表 13 行・エラー文 3 つ） | 約 0.7〜1.0 h |
| 2 | ctx 側 7 口・手本の書き換え・試しの部品 `ctx-probe` | 約 0.7 h |
| 3 | reloadRows 入れ子 row（試すだけ）・cycle の確認・8 部品の写しと `check` 時間 | 約 1.0 h（8 部品の写しで +0.3 h） |
| 4 | 手本・guide・`addon check` の字の検査 | 約 0.5 h |
| 計 | | **約 2.9〜3.2 h**（段 3 を打ち切れば 2.2 h） |

## GO（2026-12-05 夕・親が確かめ）
review2 85 点・must 1 つは対応表で直っている。GO。段 3 の既定は get/set を残す。
