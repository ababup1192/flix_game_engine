# plugin-row-contract レビュー 1 回目（12-05・opus・読むだけ）

**点数: 74 / 100**（80 に届かない。must 4 つを直せば 85 前後の見込み）

見た物: 計画本文・`~/cmp/skel0/addons/{water,sunset-sky}` の src と test・`tpl/game-starter-3d/src/{Addon,Addons,Res}.flix`・`tools/fge-addon.py`（KNOWN_HOOKS・ctx_params・reloadRows の組み立て）・engine の `Resources.reloadRow`・`Resources.With`（`--cached` の show / outline）。

## 良い所

- 案 R を捨てる理由（State の置き場・World の型が生成物になる・record-wrap / 画面 enum の payload と衝突）は正しく、3 案の比べの表も公平。
- 「書くのは自分の State と Cmd だけ」に絞ったので、同じ欄を 2 部品が書く問題が起きない。範囲の切り方は良い。
- engine 拡張が要らない主張は**正しい**。`Addon.Ctx` はテンプレートの `src/Addon.flix`、生成器は `tools/fge-addon.py`、`Resources.With[res, w]` は型変数なので row の res をそのまま受ける（`reloadRow(docId, path, reload: res -> res \ Fs.FileRead, settle: (res, w) -> w)`）。
- 例のコードに予約語（select・project・eff・spawn・region・from・run）は無い。

## must

1. **口の範囲が実物と食い違っている。** §0・§2 案 0・§7 は「sky・light・environment・post は `x -> x` で row の出番が無い」と書くが、試作ではこの 4 口も `_ctx: Addon.Ctx` を第 1 引数に持つ（`Addons.flix` の `sky(_ctx: Addon.Ctx, _res, _s, x)`、`SunsetSky.sky/light/environment` も同じ）。
   `x`（Sky3d など engine の閉じた型）を row にしないのは正しいが、**ctx の引数は row にしないと「Ctx の欄を消すと全部品が壊れる」が残る**（sunset-sky は ctx を読まないのに、`Addon.Ctx` の形に結合している）。
   → R'-ctx の範囲を「ctx を受ける口 7 つ全部（step・instances・draws・sky・light・environment・post）の ctx 引数」と「reloadRows」に直す。§7 の「row 化しない」は「`x` の引数は row にしない」と書き分ける。

2. **ctx を読まない部品の型が決まっていない。** 段 2 の例 `instances(_ctx: { t = Float64 | r }, …)` は、water が ctx を読まないのに `t` を要る欄として宣言している（「読む欄だけを型で宣言」と逆）。
   `{}` が書けない落とし穴と同じく `{ | r }` も書けない見込みがある。→ 読まない口は**ただの型変数**（`_ctx: c`）で受ける、を決めとして書き、段 1 で `{ | r }` と `c` の両方を試す行を表に足す。

3. **reloadRows の例が骨組みの Res の形と合っていない。** `Resources.With[{ water = Res | r }, w]` と `rs -> { water = … | rs }` は、res の一番上に `water` 欄がある前提。実物の res は `Res.Res = { walk, places, ground, addons = Addons.Res }` で、部品の Res は `addons` の中にある（生成器は `rs -> get(rs)#water` で辿る）。
   → 本命の形は最初から `With[{ addons = { water = Res | r2 } | r }, w]`（入れ子 row）で、部品が骨組みの欄名 `addons` を 1 つ知ることになる。これを「部品が知る骨組みの名前が `addons` 1 つ増える」と結合の表（§3）に書き、段 3 はこの入れ子の形で確かめる。
   併せて、今の get/set が**module-cycle を避けるため**にある（生成器のコメント: 骨組みの Res・World を名指すと Addons ↔ Res が互いを指す）ことを書き、row 版の生成側 `Addons.reloadRows(): List[…With[{ addons = Res | r }, w]]` が自分の `Res` しか名指さないので cycle にならない、まで確かめの項に入れる。

4. **型エラーが出る場所が生成ファイルになる点が抜けている。** 骨組みの Ctx から `feet` を消すと、エラーは部品の側でなく `Addons.flix`（「手で直さない」生成物）の呼び出し `Addon.Water.step(ctx, …)` に出る見込み。§2 の「部品の側で止まる」「エラーは短い」は場所の点で読み違えやすい。
   → 段 1 に「Ctx から欄を 1 つ消し、エラーの行がどのファイルに出るか・文面に欄名が出るか」を 1 本足す。生成物に出るなら `addon check` か guide の行で「生成物の行に出たら、その行が呼ぶ部品の ctx の型を見る」と案内する。

## should

1. 段 1 の表に足す行:
   - `type alias` に row の引数を持たせる形（`type alias Reads[r: RecordRow] = { t = Float64 | r }`）が書けるか。書けるなら部品の手本が短くなる。§2 案 R の「型 alias は row の合成を書けない」は「2 つの row をつなぐ（concat）は無い・row の引数は持てる見込み」と書き分ける。
   - 型変数の名前 `r` は Region でよく使うので、`region` を持つ関数で row と衝突しないか（名前を `c`・`rest` にしておけば済む。手本の名前を決める）。
   - テストで `Addon.Ctx` を全部組まず `{ t = 0.0 }` だけ渡せるか（`TestAddonSunsetSky.ctx()` が 4 欄を全部書いている。row なら要る欄だけで済み、テストが Ctx の変更に強くなる。利点の表に足す）。
2. `{ +x = … | r }`・`{ -x | r }` は Flix の文書（Records の章）に extension / restriction として載っている物。「あるかを確かめる」より「0.80 で通るか 1 行で見る」程度でよく、案 R を閉じる根拠は §2 の 3 つで既に足りている。段 1 からは外してよい（時間を ctx 側へ）。
3. 「lint は足さない（部品の型で足りる）」は、部品が `ctx: Addon.Ctx` と閉じた型で書いても何も止めない。`addon check` に「`addons/*/src` に `Addon.Ctx` が出たら知らせる」1 行（Python の字の検査で engine の lint ではない）を足すか、手本と guide の行で済ませるかを決めて書く。
4. 型検査の速さの比べ（2 部品・8 部品）は、8 部品の試作が無いので作る手間が見積に無い。「water を名前だけ変えて 8 つ写す」と書くか、2 部品と 0 部品の差だけにする。
5. §3 の「案 0 の型エラー: alias の名前で読める」は、Flix が alias を展開して record を出す場合がある（未確認）。段 1 で案 0 の側のエラー文も 1 つ並べると、比べが公平になる。
6. `probes`・`drives` の後回しは良いが、8 口に入らない理由（flow の語彙）を 1 行で `engine-skeleton-recipes.md` の §4 のどこに当たるか指しておく。

## 確かめの段 1 は十分か

ctx の基本形・更新・effect との組・alias への unify は押さえている。足りないのは must 2・4 と should 1 の 4 行（`{ | r }` と型変数・エラーの出る場所・row の引数の alias・テストで小さい record を渡す）。これを足せば段 1 だけで R'-ctx の可否は決まる。

## 予約語

例のコードに無い。欄の名前 `t`・`dt`・`feet`・`yaw`・`water`・`addons` も予約語ではない。
