# notice-type レビュー 1（読むだけ・java/make は回していない）

採点: **70 / 100**。方向（`String -> Unit` の口を消し、出し方を enum に閉じる・`\ ef` を外す）は良い。
ただ「型で forEach の誤用が止まる」という中心の主張が言い過ぎで、抜け道が 1 つ残る。並行と回帰テストと notice-fix1 との順序も書き足しが要る。

## 必須（直さないと実装に入れない）

1. **型だけでは止まらない抜け道がある。** `WarnSink.warnThen(w, line, ())` は純粋な `Unit` を返すので、
   `List.forEach(l -> WarnSink.warnThen(w, l, ()), xs)`（forEach の値を match で受けても同じ）・`List.foldLeft` で Unit を回す形は型が通り、今と同じく呼び出しごと消える。
   `Log.warnThen(.., ())` も同じ形で今も開いている。止める形: lint を 1 つ足す —「`*Then`（warnThen・warnAllThen・fellBackThen）の続きの値に `()` を渡さない」
   （続きが Unit なら知らせる意味が無いので例外が要らない）。行の正規表現で足りなければ engine_tools の Flixlint（AST）で。
   `let _ =` は既に `bin/fge value-discard` が全部止めているので、§冒頭の「今は通る」は「lint で止まっている・forEach だけが開いている」に直す。
2. **§7 のコンパイルの確かめが自明。** 挙げた 3 形（`List.forEach(ctx#warnOnce, ..)` など）は欄が関数でなくなるだけで落ちる。
   確かめるべきは必須 1 の抜け道の形で、「型は通る → 足した lint が止める」の 2 点を notes に残す形へ書き換える。
3. **VideoOut の並行を今決める。** 今の VideoOut は `warnOnceIn(seen)`（ConcurrentHashMap・IO）で出ている。純粋に固定して `Once(Ref[Set])` を渡すと、
   4 本の糸で Ref の読み書きが競り、同じ文が何度も出る・Collect が欠ける。「段 C で見て決める」でなく、`Once` を最初から並行安全な set
   （`ConcurrentHashMap.newKeySet` を unsafe IO の中で）で持つ形を推す。知らせる時だけ通るので値段は問わない。case も増えない（決めること 2 の後半が消える）。
4. **元の穴の回帰テストを段 C に明記。** 穴は「Paint の面の知らせ 3 種が純粋な口で 0 件」だった。notice-fix1 の
   `testSurfaceNoticesWarnThroughAPureTypedWarnOnce` を `collecting` で受ける形へ移し、件数は合計でなく 3 種（同じ z・Param 未渡し・World 読み）それぞれで見る。
   SortingLayer の 5 つの口・Output の音・群れ（slowGroupLine）も 1 本ずつ。今の計画の段 C は「起動して見る」だけで、テストが無い。
5. **notice-fix1 との順序を計画に書く。** notice-fix1 を先に main へ入れ（直し＋テスト）、この計画はその上で `Paint.notedAll`（notice-fix1 で新設・
   `warnedSlowGroups` は廃止）を `warnAllThen` に置き換える。§1 の表の「迂回」に `Paint.notedAll` を足し、`warnedSlowGroups` を消す。
6. **移行メモの版。** 最新のタグは v0.126.0 で `docs/migrations/0.127.0.md` は未リリースの書きかけ。0.128.0.md を作らず 0.127.0.md へ足す。
7. **誤りになる案内を段 D で必ず直す（短くする相談とは別）。** `bin/lint-rules/value-discard.json` の hint が `match ctx#warnOnce(行) { case () => 続き }` を勧めている・
   `docs/error-handling.md:81` の同じ行・`docs/z-bands.md:59` の `{ warnOnce = 集める口 | ctx }`・`docs/flix-conventions.md:39` の `ViewCtx#warnOnce`。
   どれも変更後は通らない書き方になる。`.claude/rules` は `make rules` で作り直す。

## 推奨

1. **別案を 2 つ並べて WhyNot に残す**（人の方針「安全な形がベスト」・「決める前に別案もスパイク」）。
   (a) 戻り値で行を返す: SortingLayer の中は `(items, lines)` を返し、`\ IO` の端（Runner・VideoOut）で出す。unsafe IO が 0 になる。compose が engine の中だけの口なら現実的。
   (b) `eff Warn`: Paint は既に効果を持つので合うが、ゲームの View（純粋）の型が広がるので不可。
   採らない理由を 2 行ずつ書けば、次に読む人が同じ所で迷わない。
2. **値が使われない時は出ない・回数が増えうることを WarnSink の WhyNot に 1 行。** `let x = warnThen(..)` の x が通らない分岐でしか使われなければ出ない。
   また SpecFacts の記録にあるように、純粋な let が closure の中へ動かされると呼ばれる回数が増えうる（Once 以外は重複しうる）。テストで回数を厳しく見るのは Once の時か、lambda を挟まない形で。
3. **名前。** `WarnSink` は通じる（spdlog・Serilog の sink。NLog は target・slog は Drain・Godot 4.5 は Logger）。採ってよい。
   `onceEach()` は英語として読めないので `deduplicating()` か `oncePerLine()` を推す。`printing()` も `stderr()` の方が出し先が読める（任意）。
4. **段 C を 2 つに割る。** C1 = engine_world（Paint 22・Hitch・Halt・DevTools・Runner・Output）、C2 = engine_full の VideoOut・RemoteDebug・bench 4。
   型検査の単位とパッケージをそろえ、C1 の緑を確かめてから C2。RemoteDebug の所在（パッケージ）も書く。
5. **`\ ef` 外しの確かめを計画の時点で。** `submitGpuItems`・`drawPassPlan`・`submitGpuItemsWith`・`renderPasses`・`notePassIssues` に知らせ以外の ef の用途が無いかは `refactor show` で今見られる。段 C に持ち越さない。
6. **Collect の順と読み口。** 「順に集める」なら先頭へ足して読む側で reverse するのか、`Ref.get` の生の列を読ませるのか。テストが読む口（`collected(ref)` など）を作るかを書く。
7. **Print の使い所。** `viewCtxOfFonts` は毎コマ同じ文を出す。使う所（描き出し・テスト）を確かめ、Once へ寄せられないか。
   z-bands の「描き出しはこの口に集まった文面で止める」は、engine_tools に ViewCtx#warnOnce を差し替える所が見当たらない。記述が古いなら段 D で直す。
8. **api-digest。** 今 `warnOnce`・`warnOnceWith` の行は無い。「消す」は不要で、`WarnSink` の行を足すだけ。
9. **段 A のテスト「`warnAllThen(w, Nil, v)` は w を見ない」は外から見えない**（Quiet と区別できない）。「Nil なら何も集まらず v が返る」に言い換える。
   代わりに「純粋な関数を通した `List.map`/`foldLeft` の値として使っても集まる」を Collect と Once の両方で。
10. **§5 の優先度。** SpecFacts.fresh/tableFrom は毎コマ・面ごとに表が空になる性能の穴で、別計画の中くらい。
    `Baked.missingOf` は前の入力（名前の列と集まりの参照）と比べてから前の答えを返す作りなので、使い回されても答えは正しい → 「要確認」を外して低。IdentityCache も同じく低。別計画でよい。
11. 計画のコードに予約語は無い（`sink`・`line`・`lines`・`value`・`w` は可）。

## 決めること §8 への意見

1. 名前: WarnSink に同意（`onceEach` は改名）。
2. 純粋に固定: 同意。並行は今決める（必須 3: Once を並行安全な set で）。
3. 一度に全部: 同意。ただし notice-fix1 の後に・C を C1/C2 に割る。
4. SpecFacts は別計画: 同意（中）。Baked・IdentityCache は低。
5. `Log.warn` の公開は見送り: 同意。必須 1 の lint が `Log.*Then(.., ())` も止めるので、安く Log 側も閉じる。
6. docs を短くするのは後で相談: 同意。ただし必須 7 の誤りになる行は相談を待たずに直す。
7. `isQuiet` 見送り: 同意。VideoOut の書き出しは毎コマ数十 ms の描きの横で、50 µs の線は妥当。

足りない決め:
8. lint を足すか（推: 足す。必須 1 と連動）。
9. 別案 (a) 戻り値で行を返す形を 30 分スパイクするか（推: SortingLayer の 5 つだけで試し、差分の大きさで決める）。
10. notice-fix1 を先に入れて上書きする順でよいか（推: そうする）。
