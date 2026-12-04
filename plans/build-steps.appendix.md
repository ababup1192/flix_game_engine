# build-steps 付録: swarm 2 回目 51 手の 1 手ごとの表

出どころ: `~/Documents/flix_ge_workspace/engine_compare/bench_perf/transcripts_fge/flixge_swarm.jsonl`（jq で tool_use と結果の頭・長さを抜いた）。
分けの名前は 1 回目（handoff_flixge.md の表）と同じ。1 手に複数コマンドがある時は主な目的で分けた。
印: ★＝結果が 8,000 字超で文脈に乗った（丸ごと cat。以後の毎ターンに乗る＝1 つ約 $0.1）／×△○＝減らせるか（×=要る・△=一部・○=減る）。
直しの記号（第 2 版）: R=組み合わせの見本・T=テンプレートの片付け（starter-trim の a+）・D=描き出しと測りの道具・S=`refactor search` が 0 件なら engine の pub から近い名前を出す・P=古い生成物の作り直しと `fge lint` の UX・L=lint を PostToolUse で前に寄せる・H1=hook のバグ（script の中の語）・H2=hook の「最初の 1 回だけ止める」を答え付きで通す・N=標準に無い名前の表（処方箋）・G=guide の並びと長さ。

| # | 分け | 何をしたか | 減 | 直し |
|---|---|---|---|---|
| 1 | 起動 | `fge status`・ls・project.json・AGENTS.local.md | × | - |
| 2 | テンプレートを読む | Main・World・Game・Makefile を丸ごと cat ★（11.5k） | △ | T |
| 3 | API を探す | `guide perf2d`・`guide 引数 args`・`guide 1280` を 1 手に 3 つ＋View ほか 6 本を cat。出力 33KB は file に逃げ文脈に乗ったのは頭 2KB（★でない） | ○ | G |
| 4 | 文書を読む | 逃げた file を grep（引数）・engine の docs を ls | ○ | G |
| 5 | 文書を読む | 同 file を sed・performance.md の見出し | ○ | G |
| 6 | 文書を読む | performance.md 685-790 行 ★（9.1k）＋`guide input-platform` | △ | R |
| 7 | API を探す | engine の bench を grep（MultiMesh2d.build）・`api MultiMesh2d`（.flix に grep。ゲームの `refactor search` は engine の pub を引かない） | ○ | S |
| 8 | API を探す | bench・templates を grep（MultiMesh2d・SpatialGrid）・crowd2d を ls（.flix に grep・同上） | ○ | S |
| 9 | API を探す | bench/crowd2d の Crowd.flix と sprite_stress の Bench.flix を cat ★（8.7k・実例を engine の bench へ探しに。bench はゲームの索引に入らず cat になる） | △ | R |
| 10 | テンプレートを読む | View・Res を cat ★（12.5k）・sprite.json の頭 | △ | T |
| 11 | API を探す | `api PxSpriteAtlas`・`api SpatialGrid`・`refactor show MultiMesh2d.withRotations` | △ | R |
| 12 | API を探す | MultiMesh2d.flix を sed・PxSpriteAtlas の pub を grep（.flix に sed/grep・同上） | ○ | S |
| 13 | テンプレートを読む | SampleDoc ほか 7 本を cat → read-guard hook が「最初の 1 回は止める」で出力なし（空振り） | ○ | H2 |
| 14 | テンプレートを読む | 13 と同じ cat の打ち直し ★（11.9k） | △ | T |
| 15 | テンプレートを読む | `api Flow.Cli.envOr`・`refactor search atan2`（0 件）・shader・theme を cat・テストを grep | △ | R・N |
| 16 | テンプレートを読む | walk.flow・TestStarts・TestGame・TestRules を cat | ○ | T |
| 17 | テンプレートの片付け | SampleDoc.flix を群れの Doc へ書き換え | △ | T |
| 18 | テンプレートの片付け | sample.kind.json を書き換え | △ | T |
| 19 | 書く | World.flix（群れの規則） | × | R（見本があれば短くなる） |
| 20 | 書く | View を主人公から魚の MultiMesh2d へ（python）。script 内の語 heroBox を hook が grep と取り違え、壊れた途中で索引を作って失敗（バグ） | ○ | H1 |
| 21 | 書く | 20 と同じ python の打ち直し | ○ | H1 |
| 22 | テンプレートの片付け | Controls・Game・Main・Starts・E2e から keys・主人公を python で除く（`refactor search --cached`） | ○ | T |
| 23 | テンプレートの片付け | `initialWorld` の使い手を grep | ○ | T |
| 24 | テンプレートの片付け | SceneRender を sed・sprite.json の note を直す | ○ | T |
| 25 | テンプレートの片付け | TestDocs の頭を読む | ○ | T |
| 26 | テンプレートの片付け | TestDocs を sed・TestStarts を書き換え | △ | T |
| 27 | テンプレートの片付け | World.fromSchool を足す（テストが主人公の World を引いていた） | △ | T |
| 28 | コンパイルエラーの直し | check.log を読む（E0237 `Int32.clamp` は pub でない・E7685・E2136）・`api Num` を grep | ○ | N・R |
| 29 | コンパイルエラーの直し | `refactor search atan --cached`（ゲームでは 0 件。engine では `Num.atan2` が出る）・engine の src を grep | ○ | S |
| 30 | コンパイルエラーの直し | `api DocField` を grep（range の引数は Float64） | ○ | N・R |
| 31 | コンパイルエラーの直し | sed で 3 つ直して check OK | × | - |
| 32 | テスト・仕上げ | `task doc-schema`・test（palette の写しが古くて 1 本落ち） | ○ | P |
| 33 | テスト・仕上げ | `task palette`・test・flow run | ○ | P |
| 34 | 描き出しで確かめる | `fge render main`（GPU で魚が出た） | × | - |
| 35 | 描き出しで確かめる | main.png を Read（群れがまだ見えない） | ○ | D |
| 36 | 描き出しで確かめる | renderFrames を 180→600 に sed して再描き・PIL が無く切り抜きが落ちた | ○ | D |
| 37 | 描き出しで確かめる | sips で切り抜き・拡大 | ○ | D |
| 38 | 描き出しで確かめる | main.png を Read（再） | △ | D |
| 39 | 描き出しで確かめる | crop.png を Read | × | - |
| 40 | 測り | renderFrames を 600→1 に戻して render を 2 回・時間を見た（描き出しの cache で無意味と後で気づく） | ○ | D |
| 41 | 測り | flow の wait 0.1 と 5 を変えて 2 回流し時間を見る | ○ | D |
| 42 | 測り | wait 0.1 と 20 でもう 2 回（1 コマ約 3.3 ms と出した） | ○ | D |
| 43 | 書く | run.sh を書く | × | - |
| 44 | 書く | game.mk の run を grep（run.sh から引数を env で渡す形の確認） | △ | G |
| 45 | 描き出しで確かめる | `render quit`（見本の場面）・scenes.json を見る | △ | T |
| 46 | 描き出しで確かめる | quit.png を Read | △ | T |
| 47 | テスト・仕上げ | AGENTS.local.md の画風・scenes.json の題・NOTES.md（status の促し。人の決めで要る） | × | - |
| 48 | テスト・仕上げ | `reference update`・check・test・`fge lint`（task 一覧が出ただけで走らない UX・make lint が正） | △ | P |
| 49 | テスト・仕上げ | `make lint`（test-branch 違反）・`fge quadratic` | ○ | L |
| 50 | テスト・仕上げ | TestRules を python で直す（`Option.getWithDefault` を使うなと lint。PostToolUse で前に寄せれば #49 と一緒に消える） | △ | L・T |
| 51 | テスト・仕上げ | `make lint`・flow run・`reference check` で締め | ○ | L |

## 数え
- 分けごと: 起動 1・文書を読む 3・テンプレートを読む 6・テンプレートの片付け 8・API を探す 6・書く 5・コンパイルエラーの直し 4・描き出しで確かめる 8・測り 3・テスト・仕上げ 7（計 51）。
- ★ の手: #2・#6・#9・#10・#14（5 手。#3 は 33KB が file に逃げ文脈は頭 2KB なので数えない）。hook の空振り: #13・#20（打ち直し #14・#21 を足すと 4 手）。python で流したテンプレの書き換え（#20-22・#24・#26・#27・#50）の出力は約 16k 字。
- .flix へ grep・sed・cat を使った所: #7・#8・#9・#12（engine の bench と src）・#29（engine の src。refactor の索引が 0 件だった後）。refactor は #11・#15・#22・#29 の 4 回（hook が替えた 13・20 を除く）。
- 費用の概算（2 回目の記録の合計から逆算）: input 5.09M（cache read）×$0.30/M＋ 書き込み 130k×$6/M＋ 出力 40k×$15/M ≒ $2.9。1 手の素の値段 ≒ $0.05〜0.06。
