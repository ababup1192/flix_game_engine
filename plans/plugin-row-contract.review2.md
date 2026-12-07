# plugin-row-contract レビュー 2 回目（12-05・opus・読むだけ）

**点数: 85 / 100**（80 を越えた。must 1 つを直せば実装へ進んでよい）

見た物: 計画本文（第 2 版）・review1・`~/cmp/skel0/addons/{water,sunset-sky}/src`・`tpl/game-starter-3d/src/{Addon,Addons,Res}.flix`・`Controls.flix` の reloadRows の呼び手・`tools/fge-addon.py`（generate の Res の型・ctx_params・reloadRows の組み立て）・engine の `Resources.reloadRow`（`--cached` の show）。

## review1 の must への対応

| must | 判定 |
|---|---|
| 1 口の範囲 | 直った。§0・§1・§2・§7 で「ctx 引数は row・`x` は row にしない」と書き分けてある |
| 2 読まない口の型 | 直った。`_ctx: c` を決めにし、`{ \| r }` との比べを段 1 の必須に入れた |
| 3 reloadRows の入れ子 | 形は直った（`{ addons = { water = Res \| c2 } \| c1 }`）。module-cycle の確かめも段 3 に入った。ただし下の must 1・should 1 |
| 4 エラーの出るファイル | 直った。§3 の表・案内の 1 行・段 1 の ② |

should 1〜6 もすべて表に反映済み。0 部品で `Addons.Res = Unit`、1 部品以上で `{ water = …, sunsetSky = … }` の閉じた record になる生成器の形とも、入れ子 row は unify する見込み（`{ addons = Res | r }` の `Res` が閉じた record でも Unit でも通る）。

## must

1. **段 3 に「生成器と骨組みの呼び手を直す」が無く、移り方も決まっていない。** row 版の `Addon.Water.reloadRows()` は引数を取らないので、
   - `tools/fge-addon.py` の reloadRows の組み立て（今は `%s.reloadRows(rs -> get(rs)#f, (a, rs) -> set({ f = a | get(rs) }, rs))` を作る）を `%s.reloadRows()` へ、生成側のシグネチャを `reloadRows(): List[…With[{ addons = Res | r }, w]]` へ、
   - 骨組み `Controls.flix:39` の `Addons.reloadRows(r -> r#addons, (a, r) -> { addons = a | r })` を `Addons.reloadRows()` へ
   直す必要がある。§2 の「生成ファイルは変わらない」は ctx 側だけの話で、reloadRows では生成器も骨組みも変わる。
   さらに、get/set の部品と row の部品が混ざると生成器は 1 つの形で組めない。→ 段 3 に上の 2 か所を書き、**全部品を一度に替える（生成器は 1 つの形だけを出す）**か、生成器が部品ごとに形を見分けるかを決める。「get/set に戻す」時に戻す所（生成器・Controls・water）も同じく列べる。

## should

1. **reloadRows の row 化は結合が §3 の書きより大きく、得が書かれていない。** 部品は `addons` だけでなく、**自分の欄名 `water` も字で持つ**。この欄名は生成器が `camel(フォルダ名)` で決める物（`sunset-sky` → `sunsetSky`）。今は欄名を知るのは生成器だけで、部品は get/set（lens）で名前を知らずに済んでいる。
   row 版は「部品のソースの欄名 ＝ 生成器の camel(名前)」という約束が増え、フォルダ名を変えると生成物で型エラーになる。
   §3 の「部品が知る骨組みの名前」を **`addons` と自分の欄名の 2 つ**に直し、得（引数 2 つが消える・テストで res を組みやすい？）を 1 行で書く。得が引数 2 つだけなら、段 3 は**既定で get/set を残し、試すだけ**の扱いにするのを勧める（ctx 側だけで計画の主な得は取れる）。
2. **段 2 の例が実物と合わない。** §1 のとおり water は `step` を持たない（口は instances・textures・reloadRows）。段 2 の「water の `step(ctx: { dt … | c }, …)`」は消すか、「step を持つ部品が出た時の形」と書き分ける。
3. **今の 2 部品はどちらも ctx を読まない。** 段 2 は 4 つの口を `_ctx: c` に替えるだけで、「Ctx から欄を消して止まる場所が §3 と合うか」は実物では確かめられない（何も止まらない）。段 2 の確かめは段 1 の使い捨ての結果で代えると書くか、一時的に ctx を読む部品を足して見る、と書く。
4. 段 4 の `addon check` の字の検査は `Addon.Ctx` を見るが、`Addon.Cmd` は部品が正しく使う名前なので、`Addon.Ctx` の語だけに絞る（`Addon.C` の前方一致にしない）と書いておくと実装で迷わない。
5. 見積の段 1「表 12 行」は §4 の表（13 行）と合わない。小さい事だが数をそろえる。

## 予約語

例・型変数（`c`・`c1`・`c2`・`rest`）・欄名（`t`・`dt`・`feet`・`yaw`・`water`・`addons`・`sunsetSky`）に予約語（select・project・eff・spawn・region・from・run）は無い。`Region` は型名として触れるだけで問題ない。

## 判定

must 1 を直せば、レビュー 3 回目なしで段 1 へ進んでよい（should 1 は段 3 の扱いの判断なので、人か親が決めてよい）。
