
## ① 3 つの直し（notice-fix1）
- 赤: testSurfaceNoticesWarnThroughAPureTypedWarnOnce（面 1 枚＋同じ z の箱・Param 未渡し・World 読み）を純粋な型の warn で流すと 3 件の想定が 0 件（3 つとも黙っていた。件数は合計でしか見ていない）。
- 直し: Paint.notedAll(note, lines, value)（1 行ずつ match で受けて value を返す再帰）に noteSurfaceZ・noteMissingParams・noteWorld3dOnSurface・群れ（slowGroupLine）を寄せた。warnedSlowGroups は廃止。
- テスト: make test-engine_world 2106 本緑（直す前は 2105 緑 + 赤 1）。make check OK。

# notice-type 引き継ぎメモ

## ② 調べ（親の依頼で書いた担当・読むだけ）

- refactor は `search warnOnce --cached` を 1 回（4 件・フックが拾った）。ほかは .flix の字探しを grep で行った（理由: `usages` は java を起こすので禁止・`--label warnOnce` も同じ。
  `--cached` の search/show は宣言しか引けず、record の欄・引数名（`warnOnce:`・`ctx#warnOnce`）は拾えない）。
- 同じ物: ViewCtx#warnOnce 周り（App・SortingLayer・Paint 22 型・Hitch・Halt・DevTools・Runner・Output 音）。
  別物: ScenePlan.warnOnce・WebGpuMaterials.warnOnce・RenderCache.warnOnce・PhysicsWorld2d.Internal.Data.warnOnce・VideoOut.warnOnceIn・WebLayer 局所（全部 IO か Data を返す形で漏れない）。
- Paint の `noted = ... |> List.forEach(base#warnOnce)`（133 行）は、`match (noted, mergePassPlans)` の scrutinee に入っているので消えない見込みだが、
  実機で出ているかは枝 notice-fix1 側の確認が要る。`syncGenerated` の Map.forEach 内の warnOnce は GpuResources の効果の中なので残る見込み（未確認）。
- テストは `unsafe IO` の集める口を持つ（TestZStack:55・TestMultiMeshPartition:208）。穴が緑だった理由: `submit(warn: String -> Unit \ IO)` が IO の口を受けた。
- bench 4 本・VideoOut 4・RemoteDebug 1 が `_ -> ()` を `submitGpuItems`/`drawPassPlan`/`sceneItems` へ渡す。テンプレートは 0。
- 他の漏れ: SpecFacts.fresh/tableFrom（純粋な型の可変の表・畳まれて面ごとに空）・Baked.missingOf の純粋な Ref 読み（要確認）。ほか（ハッシュ・参照比べ）は決定的で問題なし。
- 命名: 業界の語は sink（ログの出し先）。Bevy は warn_once! マクロ・Godot push_warning・Unity Debug.LogWarning。
- 未測: Quiet の時の surfaceZShared などの計算の量（計画の §4）。

## ③ レビュー 1（plans/notice-type.review1.md・70 点）
- 必須 7: ①`warnThen(w, l, ())` を forEach/foldLeft に入れる抜け道は型が通る → lint「*Then の続きに () を渡さない」（Log 側も） ②§7 のコンパイルの確かめを抜け道の形へ ③VideoOut の 4 本の糸 → Once を並行安全な set で ④元の穴（面の知らせ 3 種）の回帰テストを collecting で・種類ごとに ⑤notice-fix1 を先に入れ notedAll を置き換えると明記 ⑥移行メモは未リリースの 0.127.0.md へ ⑦value-discard.json の hint・error-handling:81・z-bands:59・flix-conventions:39 を段 D で必ず直す。
- 推奨: 別案（戻り値で行を返す・eff Warn）の WhyNot・onceEach の改名・段 C を C1/C2 に・Baked.missingOf は入力を比べる作りで低。
- refactor: search 2・show 9（--cached）。.flix の grep は record の欄 warnOnce と引数の所在を見る 3 回（usages は java を起こすため）。

## ④ 直し＋スパイク（レビュー 1 の必須 7 つを計画へ・別案 (a) を 30 分）
- 計画の直し: 抜け道（`warnThen(.., ())` を回す形）を forbid.json の `then-with-unit` で止める・§7 の確かめを「型は通る → lint が止める」の 2 点に・`Once` は最初から並行安全な set（case 増えず）・
  回帰テストを 3 種ずつ（SortingLayer 3 種・Output の音・群れ）・notice-fix1 は main 入り済みで `notedAll` を置き換える順・移行メモは 0.127.0.md・案内 4 か所を段 D で必ず直す。
  推奨も取った: `onceEach` → `deduplicating`・段 C を C1/C2・`\ ef` 外しは確かめ済み・`collected(ref)`・Print は段 B の最初に確かめ・別案を §8 に表で・§5 の優先度（SpecFacts 中・Baked 低）。
- スパイク (a)（戻り値で行を返す）: SortingLayer の 5 つの def を tuple 引き回しに書いて通した（68 行変更）が、`compose`・`stack` が `(items, lines)` を返すので View の型が広がる。
  Paint 側は `buildPainted` が純粋なので `Built` に行を持たせる要る。Flix は純粋な関数を `\ IO` の引数へ渡せない（E6218）ので 22 か所とも書き換え。列を捨てる `let (x, _) =` は型が通り lint の当て所も無い。
  → **WarnSink を推す**（計画 §8 の表）。
- 副産物: `\ ef` が知らせ口だけのためだと分かった（warn を `\ IO` に替えた時に renderPasses で Unused effect 'ef'）。worktree は片付け済み（枝 warn-spike-a 削除）。
- refactor: search 2・show 約 12・usages 約 8（鍵を取って）。.flix の grep は 0（hook に止められた分は refactor で引き直した）。コードは worktree で書いて捨てた。

## ⑤ レビュー 2（plans/notice-type.review2.md・82 点）
- 1 回目の必須: ○5・△2（lint の正規表現・回帰テストの数え方）。
- 必須 4: ①lint が foldLeft の形を拾わず `f(x, ())` で誤爆・`Log.warn` の forEach も通ってしまう → 2 規則（続きが `()`／forEach・fold の中の知らせ）に分け、足す前に今の当たりを数える ②段 B は Paint.baseCtxWith が赤になり単独で通らない → B+C1 を 1 段・RemoteDebug は engine_world ③deduplicating が見えず §2 と §7 で数え方が食い違う → `deduplicating(inner)` でテストは `deduplicating(collecting(buf))` ④赤から始めるのは forbid_test.go の Go テスト、回帰テストは今の口で先に書いて緑で固定。
- 推奨 8: (a) は `_` を書かないと捨てられない（Flix は未使用の変数がエラー）と正確に・SortingLayer の中は行を返し出口 1 か所で warnAllThen の合わせ技・順に頼るテストは A だけ・引数名 sink → buffer など。
- refactor 14 回（--cached）・.flix の grep 0。

## ⑥ レビュー 2 の直し（必須 4・推奨 8）
- 必須 4 を計画へ: ①lint を規則 A（続きが `()`）と規則 B（forEach・fold の中）に分け、§7 に見本 13 行の拾った・拾わなかった表（抜け道 7 形は全部止まる・誤爆しやすい 3＋正しい 3 は全部通る）・足す前に今のコードの当たりを数える・行をまたぐ形は Flixlint へ ②段 B と C1 を「B engine_world 全部」にまとめ RemoteDebug も入れた（C は engine_full・bench だけ） ③`deduplicating(inner)`・数えるテストは `deduplicating(collecting(buffer))` ④赤は forbid_test.go、回帰テストは今の口で先に緑。
- 推奨: 取った 8 つ（§8 の (a) の理由・合わせ技・順のテストは A の 1 本・VideoOut の順は保証しない・`buffer`・case 名 `Dedup`・hint に IO の書き方・§9-5）。取らなかった物: なし。
- 正規表現は scratchpad の samples.flix に `grep -P` で当てた（java・make・flix は回していない）。数え（今のコードの当たり）は実装の時。
- refactor 0 回・.flix への grep 0。

## ⑦ 実装 段 A（型と lint）
- WarnSink（engine/src/core/WarnSink.flix）と engine/test/TestWarnSink.flix 7 本・engine_tools の TestLog に printing の 1 本。make test-engine 1686 緑・test-engine_tools 緑。
- lint 2 規則（then-with-unit・warn-inside-foreach）。Go テスト（forbid_test.go）を先に書いて赤（規則 0）→ 規則を足して緑。見本 13 行は計画の表どおり。
- 足す前の当たり（bin/fge forbid --all）: 1 か所 = engine_tools/test/TestLog.flix の `Log.warnAllThen(.., ())`（捨てる値だったので `1` へ書き直し・exempt は 0）。正当な `\ IO` 末尾の所は無かった。
- 型で止まる確かめ: forEach 版 warnThen(.., ())・foldLeft の初期値 ()・`Log.warnThen(l, ())` の 3 形は flix check を**通る**（捨てファイルは engine/test に 1 回置いて消した）。bin/fge forbid が 3 形とも止めた。
- 計画外の 1 点: engine/src は契約層で java.util.concurrent の import が engine-contract-import に止められるため、IdentityCache と同じ流儀で WarnSink.flix を skip に足した（理由は WarnSink の WhyNot）。親の確認待ち。
- 学び: テストで `let r = 純粋な式（warnThen を使う）; let got = collected(buffer)` と並べると、純粋な let が collected の後ろへ動いて 0 件になる。値を引数で渡す collectedAfter で読む。

## ⑧ 実装 段 B（engine_world 全部）
- 先に回帰テスト（SortingLayer 3 種・面 3 種・音。群れは既存）を今の口のまま足して緑を確かめてから（0bbcb71d4）、WarnSink へ移した。移した後も 2111 本緑（make test-engine_world）。
- 移した所: ViewCtx#warnOnce・viewCtxOfFonts（printing）・pickCtx（quiet）・Runner（deduplicating(printing())・App.warnOnceWith は削除）・SortingLayer の 5 def（warned を消し warnThen）・Paint（notedAll・notePassIssues・warnClashesThen・syncGenerated・applyStack・noteDuplicateStaticIds・preloadAndCover を warnAllThen / warnThen へ。syncGenerated の forEach の中の知らせは行を集めて出口 1 か所へ）・Output（warnedAll を削除し warnAllThen）・Hitch・Halt・DevTools の RemoteInput・RemoteDebug（quiet）。
- `\ ef` は submitGpuItems・submitGpuItemsWith・drawPassPlan・renderPasses・noteSurfaceZ・noteMissingParams・noteWorld3dOnSurface・notePassIssues から外した（check は ef を残しても通ったが、計画どおり外した）。
- 合わせ技（SortingLayer の 5 def は行を返し compose の出口 1 か所で warnAllThen）は採らなかった: warnThen の続きは値（items・layout・acc）で forEach の中には無く、lint 2 規則が当たらないため。
- テスト側: 数えるテストは deduplicating(collecting(buffer))。純粋な結果を評価し終えてから読む readAfter（引数で渡す）を TestZStack・TestAppSustain に置いた。群れの「同じコマを 2 回通して 2 件・字は 1 種」は生の collecting のまま。

## ⑨ 実装 段 C（engine_full の VideoOut・bench）
- VideoOut: warnOnceIn（Ref でなく ConcurrentHashMap で 1 回にする自前の口）を消し、3 か所（writeSoft・paintWebGpuFrames・streamGlFrames）とも `WarnSink.deduplicating(WarnSink.printing())` を 1 つ作って糸で共有。passImages の知らせは行を集めて warnAllThen。`_ -> ()` は quiet。
- 変わる点 1 つ: 出し先が stdout（println）から stderr（Log と同じ）へ。書き出しのログを比べる門・スクリプトは無いはず（順も stdout も保証しない）。
- bench の gl_parity（use fge::{…, WarnSink}）・webgpu_v1・webgpu_v2 の 6 か所を quiet へ。make check-pkgs の 3 本 OK。make test-engine_full（テスト 0 本）・test-engine_tools 436・test-engine 1686 緑。
- 実機（Runner の deduplicating(printing())）を起動して知らせが 1 回出る確かめは回していない（deduplicating(printing()) の外から見える形は engine_tools の TestLog で固定した）。

## ⑩ 実装 段 D（docs）
- 案内 4 か所（value-discard.json の hint・error-handling.md の表・z-bands.md の区画の行・flix-conventions.md）を WarnSink の形へ。z-bands の「描き出しはこの口に集まった文面で止める」は engine_tools に差し替える所が無かったので、実機＝deduplicating(printing())・テスト＝collecting に書き直した。
- docs/migrations/0.127.0.md に前後の表（quiet・printing・deduplicating・collecting・warnThen）を追記（0.128 は作らない）。api-digest は make api-digest で作り直し（WarnSink の行が増え、warnOnceWith・warnedAll などが減った）。
- 短くする案（実行はしていない）: ①Log.flix の WhyNot（*Then の理由・forEach で消える話）は WarnSink の WhyNot と重なるので、Log 側は 2 行にして WarnSink 側へ寄せる ②Paint の noteDuplicateStaticIds・SortingLayer の WhyNot は warnThen の続きに値を渡す 1 行で足りる ③docs/error-handling.md 決まり 3 の「戻り値が純粋な Unit …」の段落は WarnSink の WhyNot へのリンク 1 行に。

## ⑦ 実装 移す（WarnSink を engine/src/core から engine_world/src へ）
- lint を緩めない側を取り、engine-contract-import の skip と hint は main と同じに戻した。WarnSink.flix と TestWarnSink は engine_world へ。WhyNot は「並行安全な表は handler の側」に直した。
- engine_tools は engine_world を見ない（逆に engine_world は engine_tools の LogCapture を見ない）ので、printing の stderr を確かめるテストを置ける所が無い。TestLog には置かず消した（dedup と collecting は engine_world のテストで見ている）。

## ⑧ 注意書きを短く
- Log.flix の WhyNot を 2 行にし、理由は WarnSink の WhyNot へ任せた。Paint.noteDuplicateStaticIds の WhyNot は 1 行へ。SortingLayer に重なる WhyNot は無く変更なし。
- docs/error-handling.md 決まり 3 の「戻り値が純粋な Unit …」段落は 1 行（WarnSink の WhyNot を指す）へ。flix-conventions.md は残した。
- WarnSink 側へ移した事実: 型検査は通り実行しても何も出ない・*Then は返す値が unsafe IO を通るので消されない。
