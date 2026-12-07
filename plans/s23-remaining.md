# S2・S3 に残っている取り分の棚卸し（RPG 39.3 分 → 28 分以内）

読むだけの調べ（plans/engine-bench-s2.md・s3.md・cost.md・git log・go/・agents-pack/・~/.claude/projects の spike-e1/e2/d2/c1 の jsonl）。java・go・make は回していない。
.flix に grep は使っていない（go・json・md・jsonl のみ）。

## 0. 先に分かったこと

- 前回の完成 39.3 分の内訳は S1 24.0・S2 8.5・S3 6.8。S2・S3 の打ち手は計画（人の決め 2026-12-07）まで済み、**実装されたのは S3 の D（check の失敗出力）と E の小さい形だけ**。S2 の 2 本と S3 の P1a・P2・P4・P5 は main に無い。
- e1・e2（最新の S1 スパイク）は S1 の後、S2 の途中（e1 は render と画像 Read、e2 は初の flow ok が 23.5 分）で 25.9 分に止まっていて、**S2 の終わりにも S3 の commit にも届いていない**。S2・S3 の最新の通し実測は 39.3 分の走り（RPG）と PF 27.5 分のまま。
- 近い参考: c1（打ち手 C 入り、S1 20.3 分）は 27.3 分で commit まで通った。S1 の後〜commit が約 7.0 分。

## 1. 打ち手の一覧（S2・S3）

| # | 打ち手 | 計画で見込んだ分 | 入ったか（コミット） | 入った後に測ったか | 測った効き |
|---|---|---|---|---|---|
| S2-1 | 音の文言から存在しない swap を消す（asset-guard・snd・px の字） | 往復 RPG 9・PF 6 呼び（約 0.5 分）。snd-wiring が持つ | 入った 451641f23（merge fd7892c9a） | 測っていない（e1・e2 の S1 には swap 探しの記録なし。S2 の測りの起点 s1end-b も音が S1 で済む設計） | 未測定。e1・e2 の記録に「swap」を探す手は出ていない（見た範囲） |
| S2-1b | game-starter 2D・3D に最初から鳴る音 2 つ・曲 1 本・`bin/fge snd example` | rpg-starter の snd.star 参照 RPG 3・PF 2 呼び | 入った e0cd9f900（merge dbfbb3df3） | 測っていない（e1・e2 の S1 は入る前の engine。e2 は spike-s1e の worktree） | 未測定 |
| S2-2 | 音の採用（atelier → assets）の自動登録（snd build が project.json まで） | 計画のみ（snd-wiring.md） | 入っていない | － | － |
| S2-3 | `bin/fge render` が複数場面で並べた 1 枚（debug/sheet.png）を既定で書く | 合成の自作 RPG 4〜5・PF 2 呼び、画像 Read 4〜6 → 1〜2（約 0.7 分。文脈は 1.5% で効かない） | **入っていない**（go に sheet 出力なし。人の承認済み 12-07） | － | e2 は render 7 場面 → 画像 Read 7 件＋合成の自作、d2 も 10 件超を Read。いまも減っていない |
| S2-4a | `flow run` が vocab.json を自動で書き直し、check の FAIL だけで止める | 最初の run の FAIL 直し RPG 7 応答（約 1 分） | **入っていない**（go/cmd_flow.go に vocab は別口のまま） | － | e2 は `make flow-vocab` を手で打っている（24.1 分）。d2・e2 とも E2e.flix の vocab 宣言の直しに手を使った |
| S2-4b | guide の flow 案内から配られない docs/flow.md への指しを外し、動詞の表をその場に置く | 引く呼び RPG 2（約 0.3 分）＋ 4a の書き方の往復 | **入っていない**（agents-pack/guide/test-flow.md:13・3d-walk.md:15 が今も docs/flow.md を指す） | － | e1 は `bin/fge guide flow \| head -30`、e2・d2 は engine の worktree の Flow.flix を `sed -n` で読みに行った（同じ穴が続く） |
| S2-5 | 絵の知らせ S1（作った直後に rounds snap と r1 の批評を促す hook） | 絵の確かめの抜けを防ぐ（時間は縮めない） | 入った 4e2439fef（merge 915e0a4c8） | 測った（D の結果） | 鳴ったが、担当は rounds snap を 1 度も打たなかった（案内だけでは動かない） |
| S3-D | check の失敗出力を 2,500 字までに絞り、直しの案つきで出す | PF のコンパイル往復 3 応答・未使用 def | 入った 606e843d7（merge 978143766） | S1 で測った（D1・D2） | check.log を読みに行く回 0〜1、連鎖の大崩れなし。S1 の速さは縮まず。S3 の分は未測定 |
| S3-E | 編集の後に check を 1 回流して要約の頭を返す（Bash 置換も拾う PostToolUse の hook-check-nudge）、手の check と Stop は結果を使い回す | check を叩く・ログ読み、置換が 8 割で Write\|Edit の hook が見逃す件 | 入った b47fd54b8（merge 35a46a7b9） | 測っていない（e1・e2 はこの前の engine） | 未測定 |
| S3-P1a | precommit が止めた検査の本文だけを末尾にまとめ、止めなかった物は build/precommit.log へ | 門を小出しに見る RPG 11・PF 8 応答のうち約 7〜8（約 1 分） | **入っていない**（cmd_precommit.go に末尾の塊も precommit.log も無い） | － | － |
| S3-P2 | check の後に lint・規則の「出す」物を作業ツリーで知らせる（差分の取り方を 1 か所に） | 上乗せ約 3〜5 応答（flixlint を check に足せる時） | 入っていない | － | － |
| S3-P4 | game-starter・-3d の lint/rules.flix の直し方の文と、test-calc・test-branch の正解例、`bin/fge guide gate` | flixlint の先取り RPG 6・PF 8 応答の一部（P1・P2 と重なる） | 入っていない（承認不要のデータ） | － | － |
| S3-P5 | `reference update` が消えた場面の png を片付ける。端末の `rm -i`・heredoc の 120 秒止まりは bench の環境 | PF 5 応答・約 3 分（`rm -i` の待ち） | 入っていない | － | e2 は `/bin/rm -f reference/main.png reference/walk.png` と直 rm で回避、d2 も reference を手で更新。engine の穴は残る |
| S3-外 | game-starter 2D・3D の .flix から How・What のコメントを除く、starterRead（雛形の丸読みを止める。hooks.json には未登録） | S1 の最初の手の短縮（別の担当の担当範囲） | 入った fe188dbbc。ただし**starterRead は hooks.json 未登録で動いていない** | 測っていない | － |

## 2. まだ効く打ち手（見込みの分の大きい順）

分は前回の速さ（RPG は S2 約 9 秒/応答・S3 約 8 秒/応答）で応答数を換算した概算。S1 とは重ならない。

| 順 | 打ち手 | 見込み | 触る所・規模 | engine の拡張 | 人への相談 |
|---|---|---|---|---|---|
| 1 | S3-P1a 止めた検査の本文を末尾にまとめる（入っていない） | 約 7〜8 応答 ≒ 約 1.0 分（RPG）〜1.7 分（PF は 1 応答が長い） | go/cmd_precommit.go（runLint・gate）の出力を整える。小。判定は変えない | **不要**（engine/・engine_world でなく go の道具） | 人の承認は 2026-12-07 に済み |
| 2 | S2-4a flow run の vocab 自動書き直し ＋ S2-4b guide に動詞の表（入っていない） | 4a が約 7 応答 ≒ 約 1.0 分（RPG のみ）、4b が約 0.3 分。e2・d2 も docs/flow.md 相当を engine の Flow.flix の `sed -n` で引いていて、4b は今も効く | 4a: go/cmd_flow.go（vocab を run の前に流す・check の FAIL だけで止める）小。4b: agents-pack/guide/test-flow.md・3d-walk.md の 2 行と `flow --help`（データ） | 不要 | 4a の承認は済み。4b は承認不要 |
| 3 | S2-3 render のコンタクトシート（入っていない） | 画像 Read 7〜10 件 → 1〜2、合成の自作 2〜5 呼び ≒ 約 0.7〜1.0 分。e2 は 7 場面・d2 は 10 場面超を 1 枚ずつ Read | go（render の最後に並べた 1 枚を書く）と guide の 1 行。小〜中 | 不要（描き出しの出力）。**新しい出力の口なので人の承認は済み** | 済み |
| 4 | S3-P4 雛形の lint 文・test の正解例・`guide gate`（データ） | flixlint の先取り（RPG 6・PF 8 応答）の半分 ≒ 約 0.5〜1.0 分。P1a と重なるので足し算にしない | templates/game-starter・-3d の lint/rules.flix・test/、agents-pack/guide。小 | 不要 | 不要（雛形の絵の門だけ通す） |
| 5 | S3-P5 reference update が消えた場面の png を片付ける（go・小） | 約 0.3〜3 分（PF の `rm -i` 待ちは環境の分。engine の分は数応答） | go の reference update。小 | 不要 | 要（go の変更）。優先は低い |
| 6 | S3-P2 check の後の知らせ（go・中・差分の取り方を 1 か所に） | 上乗せ約 3〜5 応答 ≒ 約 0.5 分。P1a と一部重なる | go/cmd_precommit.go・差分を読む 6 本。中。commit の道を書き換えるので新旧比べが要る | 不要 | 人の承認は済み（P1a → D → P2 の順） |

入ったのに測っていない打ち手（効きを見ずに積んでいる）: S2-1（swap 文言）・S2-1b（雛形の音）・S3-E（check-nudge）・S3-D の S3 側・starterRead（未登録）。**次の実走（A'）で S2・S3 を最後まで通すまで、これらの効きは分からない。**

## 3. 今の main の完成時間の見積もり

根拠（数字）:
- S1: 最新スパイク e1 22.7 分・e2 21.2 分・d2 19.1 分・C2 16.1 分・B 19.6 分（S1 の担当が詰め中。ここでは 21 分と置く）。
- S2+S3（S1 の最初の check 緑 → commit）の実測の幅:
  - 39.3 分の走り: 24.0 → 39.3 = 15.3 分（S2 8.5・S3 6.8）。打ち手なし。
  - c1: 約 20.3 → 27.3 = 約 7.0 分（commit まで通った。tests 42・e2e 6）。
  - e2: 21.2 → 25.9 で 4.7 分たっても commit 未着手（初の flow ok は 2.3 分後。その後 `make render-all`・reference・`make run`）。
  - d2: 19.1 → 25.1 で 6.0 分たっても commit 未着手（reference update の所）。
  - つまり S2+S3 は、新しい starter（音・Doc 表・check-nudge・D）が入った今、S1 の後から commit まで約 8〜12 分と読む（e2・d2 が 5〜6 分で未完＋門の約 3 分、c1 の 7 分が下限）。中心 10 分。
- 見積もり: S1 21 ＋ S2+S3 10 ≒ **約 31 分**（幅 26〜35）。
- 28 分まで: **約 3 分**（中心）。S1 を 16〜19 分（C2・B・d2 の幅）に詰められれば S2・S3 の打ち手なしでも約 26〜29 分で届く。S2・S3 だけで 3 分削るなら、上の 1〜4 の合計約 3〜4 分が要る（足し算でなく重なりを引いて約 2.5〜3.5 分）。
- 注意: 数は 1 本ずつの記録の幅が大きい（応答数が S1 の A と B で 97 → 65 に揺れた）。S2・S3 を最後まで流した新しい実測が無い間は、上の見積もりの誤差は ±4 分。

## 4. 次の一手（推し）

1. P1a と S2-4a/4b を worktree 1 本ずつ実装（go の小さい変更・承認済み）。S2-3 は同じ回に go を触るので 1 本にまとめるか順番にする（java・go は同時に 1 人）。
2. 実装の前後で、e1・e2 のような S1 の写しではなく **S1 の終わりの写し（s1end-b）から RPG を 2 本、S3 の commit まで通す**（A'）。1 本目は今の main（入っていない物を足す前）の基準、2 本目は打ち手入り。これで S2-1・S2-1b・S3-E・D の効きも同時に測れる。
3. starterRead を hooks.json に登録するかは S1 の担当へ（S1 の最初の数手に効く）。
