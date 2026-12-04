# notice-type レビュー 2（読むだけ・java/make/flix は回していない）

採点: **82 / 100**（1 回目 70）。1 回目の必須 7 つは中身としてほぼ入った。方向（WarnSink・純粋に固定・unsafe IO を 1 mod に）と別案の比べも良い。
残る必須は 4 つ。lint の正規表現が §7 ② の主張（3 形を止める）を満たしていないこと、段 B が単独で型を通らないこと、
deduplicating がテストで見えず回数の数え方が §2 と §7 で食い違うこと、「直す前に赤」のテストがどこにあるか書かれていないこと。

## 1 回目の必須 7 つ

| # | 中身 | 判定 | 見た所 |
|---|---|---|---|
| 1 | 抜け道を lint で閉じる | △ | §7 L140 に lint は足された。ただし正規表現が foldLeft の形を拾わない（下の必須 1） |
| 2 | コンパイルの確かめを抜け道の形へ | ○ | §7 L152〜154。「型は通る → lint が止める」の 2 点になった（② は必須 1 が直れば成り立つ） |
| 3 | VideoOut の並行を今決める | ○ | §2 L49・L66〜67。`ConcurrentHashMap.newKeySet` で最初から |
| 4 | 元の穴の回帰テストを種類ごとに | △ | §7 L147〜148 に入った。ただし数え方が §2 L70〜71 の WhyNot と食い違う（必須 3） |
| 5 | notice-fix1 との順序 | ○ | 冒頭 L7・§1 表 L35 |
| 6 | 移行メモは 0.127.0.md | ○ | §6 L123 |
| 7 | 誤りになる案内 4 か所を段 D で | ○ | §6 L125〜128・§7 L151 |

## 必須（直さないと実装に入れない）

1. **lint の正規表現が foldLeft の形を拾わない・誤爆もある（§7 L140・L152〜154・§9-5 L182）。**
   見本の行に当てて確かめた（perl・捨てファイルは scratchpad）。`List.foldLeft((u, l) -> WarnSink.warnThen(w, l, u), (), xs)` は **miss**（`()` が foldLeft の初期値で、warnThen の続きは `u`）。
   ほかに miss: `List.forEach(l -> warnThen(w, l, other(l)), xs)`（Unit を返す関数の結果を続きに）・`let unit = (); … warnThen(w, l, unit)`・行をまたぐ書き方・`List.forEach(Log.warn, xs)` / `List.forEach(l -> Log.warn(l), xs)`（§9-5 は「lint が Log 側も止める」と書くが `Log.warn` は止まらない）。
   誤爆: `warnThen(w, l, f(x, ()))`・`warnThen(w, l, (a, ()))`（`.*` が欲張って中の `()` に当たる）。
   直し方の案（同じ見本で確かめた）: 規則を 2 つに分ける。
   - A「続きが `()`」: `\b(?:warnThen|warnAllThen|fellBackThen)\([^()]*(?:\([^()]*\)[^()]*)*,\s*\(\)\s*\)`（warnThen 自身の閉じかっこの直前が `()` の時だけ。上の 2 つの誤爆は消える）
   - B「forEach の中で知らせる」: `\b(?:forEach|forEachWithIndex)\(.*\b(?:warnThen|warnAllThen|fellBackThen|Log\.warn|Log\.fellBack)\b` と、`\bfold(?:Left|Right)\(.*\b(?:warnThen|warnAllThen|fellBackThen)\(.*,\s*\(\)\s*,`（初期値が `()` の fold）。forEach は値を使えないので例外が要らない。
   さらに、足す前に今のコードで当たる所を `bin/fge forbid` で数えて計画に書く（`\ IO` の関数の末尾で `Log.warnThen(.., ())` を返している正当な所があれば、書き直すか exempt。§7 の「例外は要らない」は数えてから言う）。

2. **段 B が単独で型を通らない（§7 L142〜146・L135）。**
   `ViewCtx#warnOnce` の型を変えると、同じ engine_world の `Paint.baseCtxWith`（Paint.flix:39。`warnOnce: String -> Unit` を受けて ViewCtx を作る）と Runner の `App.warnOnceWith` 呼びが赤になり、段 B の門「`make test-engine_world` を絞って」が回らない。
   `String -> Unit` へ戻す橋は §2 L64 で禁じているので、**段 B と C1 を 1 段（engine_world 全部を 1 担当）にまとめる**。
   あわせて **RemoteDebug は engine_world**（`engine_world/src/App/RemoteDebug.flix`。engine_full には symlink があるだけ）なので、C2 から外してこの段へ入れる（§1 L39・§6 L122・§7 L149 の「engine_full 側の置き場」を直す）。

3. **deduplicating がテストで見えない・回数の数え方が §2 と §7 で食い違う（§2 L49・L55・L70〜71、§7 L138・L143・L147）。**
   `Once` は stderr へ出すだけなので、L138 の「deduplicating が同じ文を 1 回にする（4 本の糸から同時でも 1 回）」を外から確かめる口が無い。
   また §2 L71 は「回数を厳しく見るテストは deduplicating で」と言うのに、§7 L143・L147 は `collecting` で「1 件ずつ」を数える（純粋な let が closure に動かされると 2 件になりうる、と §2 自身が書いている）。
   直し方の案: `deduplicating(inner: WarnSink): WarnSink \ IO`（中の出し先を包む。spdlog の `dup_filter_sink` と同じ形）にし、実機は `deduplicating(printing())`、テストは `deduplicating(collecting(buf))`。
   回数を数えるテストは全部これで書く。enum は `Once(##java.util.Set, Sink)` で case は増えない。`Collect` は 1 本の糸だけで使う（Ref は競る）と WhyNot に 1 行。

4. **「直す前に赤」になるテストがどこか書かれていない（§7 L137〜150）。**
   穴は notice-fix1 で直っているので、段 B/C1 の回帰テストは新しい口（`collecting`）で書く限り、直す前に赤にならない（書けない）。計画に役割を分けて書く:
   ① 赤から始めるのは lint の Go テスト。`go/internal/forbid/forbid_test.go` に規則ごとのテストを置く前例がある（`TestFrameDiagnosticsRuleStopsFrameButNotViewCtx` など）。必須 1 の当たる見本・当たらない見本を並べ、規則を足す前に赤・足して緑。
   ② SortingLayer の 3 種・音・群れのテストは、**今の口のまま先に書いて緑**を確かめ（振る舞いを固定するテスト）、それから WarnSink へ移して緑のまま。直しの途中で知らせが消えたら赤になる。

## 推奨

1. **§8 の (a) を退ける理由の書き方を正確に（§8 L164・L171）。** Flix は使わない局所変数を型検査のエラーにするので、(a) で列を捨てるには `let (items, _) =` と **わざわざ `_` を書く**必要がある（読めば分かる捨て方）。
   WarnSink の forEach の穴は何も書かずに消える分、むしろ見えにくい。「止める lint の当て所も無い」も言い過ぎで、`let \(.*,\s*_\s*\)\s*=\s*(?:SortingLayer\.)?(?:compose|stack)\(` のように口の名前で当てられる。
   退ける理由は「View の型が広がる・22 か所の書き換え」で十分に立つので、そちらを主にし、抜け道の行は「どちらにも残る。WarnSink は lint で、(a) は `_` を書く手間で止まる」と並べる。推しは WarnSink のままでよい。
2. **(a) との合わせ技を検討（任意）。** SortingLayer の中の 5 つの def は行を集めて返し、`compose` の出口 1 か所で `warnAllThen(w, lines, items)` を呼ぶ。View の型は変わらず、`warnThen` の呼び所が 5 → 1 に減る（抜け道の面積が減る）。スパイクの 68 行の差分の中身がそのまま使える。
3. **Collect の順に頼るテストは A の 1 本だけに（§2 L57・§7 L139）。** 段 B 以降は「種類ごとに含まれるか・件数」で見る。最適化で純粋な式が動くと順や件数が揺れうる。
4. **VideoOut の知らせの順は保証しない、と WhyNot に 1 行（§2 L66）。** 4 本の糸のどれが先に出しても同じ文なので困らないが、書き出しのログを比べる門があれば順で比べない。
5. **引数名 `sink: Ref[List[String], Static]`（§2 L56〜57）を `buffer` へ。** WarnSink 自体が sink なので、集める Ref まで sink と呼ぶと読み違える（予約語ではない）。
6. **enum の case `Once` と構築子 `deduplicating` の名前をそろえる（任意・非 pub）。** `Dedup` など。外からは見えないので軽い。
7. **lint の hint に `\ IO` の中の書き方も（§7 L141）。** 「IO の関数の中なら `Log.warn(..); 続き` でよい（消えない）」を足すと、必須 1 の数えで当たった IO の所の直し方が分かる。
8. **§9-5 の文を直す。** 「lint が `Log.*Then(.., ())` も止める」に加え、「`Log.warn` を forEach に渡す形は規則 B で止める」と書く（必須 1 の B が入れば成り立つ）。

## §9 の決めること 9 つ

1. 名前 `WarnSink`: 同意（ログ基盤の sink。造語でない）。`deduplicating` も同意。必須 3 の形なら `deduplicating(inner)` になり、spdlog の dup filter と同じ考え方で通じる。`printing`・`collecting`・`collected`・`quiet` も英語として読める。
2. 純粋に固定・並行安全な set: 同意。
3. 一度に全部・1 つの枝: 同意。ただし段は A → B+C1（engine_world・RemoteDebug を含む）→ C2（engine_full の VideoOut・bench 4）→ D（必須 2）。
4. SpecFacts は別計画（中）: 同意。
5. `Log.warn` の公開は見送り: 同意。ただし「lint が止める」の根拠は必須 1 の規則 B が入ってから（推奨 8）。
6. docs を短くするのは後で相談: 同意。
7. `isQuiet` 見送り: 同意（50 µs の線も妥当）。
8. lint を足す: 同意。正規表現は必須 1 の 2 規則と Go テストで。
9. 別案 (a): WarnSink の推しに同意。理由の書き方は推奨 1、合わせ技は推奨 2。

## 名前・予約語

- 計画のコード例に予約語は無い（`sink`・`line`・`lines`・`value`・`w`・`Print`・`Once`・`Collect`・`Quiet` は flix-reserved.json に無い。当たったのは `static` だけで、型の `Static` は可）。
- 造語なし。`WarnSink`・`deduplicating`・`collecting`・`collected` は業界の語か普通の英語。

## このレビューの引き方

refactor（全部 `--cached`）: 14 回（search 6・show 5・outline 2・usages 1 は `--cached` 不可で断られた）。
.flix への grep: 0。grep を使ったのは JSON（flix-reserved・value-discard・forbid）と Go のテスト（forbid_test.go）だけ。ファイルの所在は find（名前だけ）。
