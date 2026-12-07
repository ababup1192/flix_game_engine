# art-skill-gate レビュー 2（読むだけ・opus）

対象: plans/art-skill-gate.md 第 2 版。実物で確かめた物: bin/lint-rules/hooks.json・rounds.json、go/internal/rounds/rounds.go（snap の案内）、
go/internal/px/rounds.go（px snap が rounds.Run を呼ぶ）、go/internal/hooks/searchnudge.go（担当ごとの印）、
agents-pack/settings.json・codex-hooks.json・.claude/settings.json、agents-pack/skills/pixel-art/SKILL.md、agents-pack/rules/drawing.md。

## 点数: 77 / 100（前回 66）

review1 の上位 3 つはすべて直った。筋（絵が出来た直後に次の 1 手を名指しする・入口は rounds snap 1 つ・止めは S2 以降）は良い。
残る減点は、実際の絵の出方（1 本のスクリプトが sprite.json を何枚も出す）と rounds の既存の止まり方（askAt=2）に知らせが合っていない所、
S1 の合否が決まっていない所、hook の状態の持ち方と配線の細部。

## ① review1 の指摘の確かめ

| 指摘 | 第 2 版 | 判定 |
|---|---|---|
| 見本を px build --sheet から rounds snap へ・atelier/ も見る・hook で PNG を作らない | 案 1 と「注意」に反映 | 直った |
| px critic-ask/done をやめ rounds snap の r1 案内に寄せる・brief.md・合言葉・rounds.json | 案 2 に反映 | 直った（ただし下の B・F） |
| 止めは SubagentStop 主・指紋ごとに 1 回・stop_hook_active の 2 回目は通す・S1 に入れない | 案 3 と S1-4 | 直った |
| 種類を「go の道具＋データ＋配る配線」と書き、配る配線を承認の項目に分ける | 「種類の書き方」と人へ聞く 1 | 直った |
| 目的 1 行・10 分の間引き・BLOCKING の直した数・B/C1/C2 の 3 行・「傾き」にとどめる | 反映 | 直った |
| notes の測りの置き場・知らせの見本の場所 | 反映 | 直った |

配る AGENTS（AGENTS.core.md）へ足す案は無い。rpg-starter への案内も無い。減点なし。

## ② 新しい穴

### A. 1 本のスクリプトが sprite.json を何枚も出す（重い）
- 事実の表の C1 は「描いた後 PNG 7 枚」。gen_sprites.py 1 本で敵・主人公・小物の sprite.json を何枚も書くのが普通の形。
- 今の案は「sprite.json ごとに指紋・知らせ・rounds snap・合言葉・批評」。rounds snap は 1 つの sprite.json しか取らない（rounds.go の snap は位置引数 3 つ）。
  素直に従うと snap 7 回・批評 7 回（2〜4 分 × 7）になり、費用の見積もり（批評 1 回）と合わない。担当は 1 枚だけ snap して残りを流すのが目に見える。
- 決める事: 周回の単位を「生成スクリプト 1 本（か 1 回の Bash）で変わった sprite.json の束」にする。
  知らせは変わった束を 1 通で並べ、rounds snap に sprite.json を複数取らせて 1 枚のシートにする（px build --sheet は pxsrc しか取らないので、rounds 側に要る）。
  合言葉も束の指紋 1 つ。これを案 1・2 と費用に書く。

### B. 知らせが rounds の止まり方（askAt=2・maxRounds=5）を見ていない（重い）
- rounds.json は askAt=2。r2 を積むと snap は「ここで止める。依頼主に 3 つ聞き、返事まで r3 を描かない」を出す。pixel-art SKILL.md も「r2 で止める」。
- 案 1 の知らせは指紋が変わるたび（10 分ごと）に同じ文「rounds snap で見本を作れ・r1 の批評を頼め」を出す。r2 の後に直しても、また snap を促し r3 へ押す。
  知らせが周回の上限に逆らう形になる。
- 名前（`<名前>`）を担当が毎回好きに付けると debug/history が分かれ、askAt も maxRounds も効かない（r1 がいくつもできる）。
- 決める事: hook が名前を決めて文に入れる（生成スクリプトの名前か sprite.json の名前から機械で）。文は debug/history/<名前> の今の周で変える
  （周が無い → r1 と批評の依頼 / r1 済み・批評済み → r2 で BLOCKING を全部直す / r2 以上 → 知らせない）。
- ベンチ（依頼主がいない自走）で r2 の「止めて聞く」をどう扱うかも書く。親が `--max 2` を渡す形か、r2 の案内をそのまま報告に積む形か。今のままだと「直しの 1 周（r2）」の後に担当が止まるのか進むのかが回ごとに揺れ、測り 6（費用）が比べられない。

### C. S1 の合否が無い（測れない合否）
- 測り 1〜6 は数える物の列だけで、「S1 の後に何が出たら S2（止め）へ進む／知らせのまま採る／戻す」の線が無い。
  例: 「知らせの次の 3 手に snap か批評の依頼が入った率が 2 回とも 0 → 知らせは効かない → S2」「批評あり かつ 人の評価が B・C1 より上 → 採る」。
  1 回ずつで「傾き」にとどめるなら、傾きの向きでどう動くかを先に書く。
- 知らせの回数を jsonl から数える前提は確かめていない（PostToolUse の additionalContext が記録にどう残るかは Claude Code の形次第）。
  hook が自分で 1 行の記録（時刻・担当・名前・周）をキャッシュの置き場に書けば、記録の形に縛られず数えられる。searchnudge.go は既に `<cache>/fge/search-nudge/<担当のハッシュ>` に持っているので同じ置き場で良い。

### D. hook の状態の持ち方が書かれていない
- 前の指紋をどこに持つか（担当ごと＝searchnudge の nudgeMark の組か、ゲームの根ごとか）。担当ごとなら、絵の担当が描いた後に主担当が Bash を打つと主担当にも出る（それを望むか）。
  ゲームの根ごとなら、主と副の 2 通は出ないが、知らせが絵を描いていない方へ行くこともある。どちらかを決める。
- 最初の 1 回: テンプレの game-starter は assets/ に sprite.json を 1 本持つ。セッションの最初の Bash で「初めて見た sprite.json」を全部知らせると、描いていない絵に知らせが出る。
  セッションの最初の走りは指紋を取るだけ（知らせない）か、mtime がセッションの始まりより後の物だけを見る、と書く。
- 「10 分以上空いたら」が sprite.json ごとか全体かが読めない。A の束にするなら束（名前）ごと。
- 毎回の Bash で atelier/・assets/ の全部を読んでハッシュするのは、mtime と大きさで先に絞る、と書く（安いと言う根拠）。

### E. 配る配線の細部が実物と合わない
- agents-pack/settings.json の PostToolUse は既に `Write|Edit`（art-edit・flix-touch）と `Grep|Bash`（search-nudge）の 2 組。「Bash を足す」ではなく、
  新しい hook を両方の組に足す（か `Write|Edit|MultiEdit|Bash` の組を 1 つ足す）と書く。MultiEdit も PreToolUse の asset-guard と同じく入れる。
- codex-hooks.json は PostToolUse が `Edit|Write|apply_patch` の 1 組だけで、Bash の組が無い（search-nudge も配っていない）。Codex で Bash の PostToolUse が来るかを確かめる段を S1 の前に置くか、Codex は Write 経由だけと割り切ると書く。
- 既に作ったゲーム（ベンチの作業フォルダを含む）へ新しい配線がどう届くか（作り直すのか・更新の口があるのか）を 1 行。ベンチが古い settings のまま走ると S1 の「仕組みあり」が実は無しになる。seen.go のマーカーで「hook が効いているか」を測りの前に確かめる、と足すと良い。

### F. 合言葉と批評の単位
- 合言葉を「sprite の指紋の先頭 8 字」にすると、r1 の批評の後に BLOCKING を直した r2 は指紋が変わる。S2 の止め（批評済みの印が無い指紋で止める）を入れた時、直すたびに止まり、批評をやり直させる形になる。
  印は「周回名 × r1」に付ける（r2 以降は批評を要らない＝SKILL.md の「r1 の 1 回」と同じ）と今のうちに決めておく。合言葉の中身は r1 の指紋のままで良い。
- 返りを積む道が「rounds note か次の周の snap」の 2 つになっている。測り 5（BLOCKING の数）と S2 の印を 1 か所で読むために、`rounds note <名前> <ファイル>` の 1 つに決める。

### G. 小さな点
- 台本: rounds snap は台本のファイルが無いと止まる。Write で直に打った sprite.json には生成スクリプトが無い。その時は sprite.json 自身を台本に渡す、と知らせの文に書く（hook は Bash の時だけ `python3 x.py` から台本を拾える）。
- px snap（pxsrc の道）は中で rounds.Run を呼ぶので、r1 の案内を rounds.snap に足せば pxsrc の道にも出る。良いことなので計画に書いておく（2 か所に書かない根拠になる）。
- 案内文を rounds.json へ出すと、rounds.go 冒頭の WhyNot（「案内の文言をコードが持つ」）と言い分がずれる。データに出しても「口の出力で毎周目に入る」点は変わらないので、WhyNot を直す作業を同じ変更に入れる。
  LoadRules は欄が無いと止まる作り（既定値で続けない）なので、新しい欄は必須にするか、無い時は案内を出さないだけにするかを決める。
- brief.md は「描いた担当の言葉を入れない」とあるが、雛形に書き込むのは描いた担当になる。「お題の文は親の依頼文をそのまま写す（自分の言い換えをしない）」と書く方が守れる。
- remind.message に 1 行（S1-3）は View の .flix を書いた時にしか出ない（事実の表では sprite の 10〜15 分後）。害は無いが S1 の効きの切り分けでは「知らせ」に数えない、と測りに書く。

## ③ 採点の内訳

| 軸 | 点 | 一言 |
|---|---|---|
| 事実と目的 | 18/20 | 表・注意・目的 1 行は良い |
| 打ち手の筋と既存の口との重なり | 20/25 | rounds snap 1 つに寄せたのは良い。複数 sprite と askAt との噛み合わせが抜け（A・B） |
| 仕様の詰め（状態・配線・単位） | 14/20 | 状態の持ち方・最初の 1 回・Codex の配線・合言葉の単位（D・E・F） |
| 測りと合否 | 13/20 | 数える物は揃うが、合否の線と知らせの数え方が無い（C） |
| 種類・承認・規約 | 12/15 | 承認の分け方は良い。WhyNot・LoadRules の扱いが抜け（G） |
| 計 | 77/100 | |

## 直すべき上位 3 つ
1. 周回の単位を「1 本の生成スクリプトが変えた sprite.json の束」にし、rounds snap に複数の sprite.json を 1 枚のシートにする形を足す。知らせ・合言葉・批評も束で 1 回（A・F）。
2. hook が名前を機械で決め、debug/history の今の周で文を変える（r1 前＝snap と批評 / r1 後＝r2 で全部直す / r2 以上＝黙る）。ベンチで r2 の「止めて聞く」をどう扱うか（--max か報告へ積む）を決める（B）。
3. S1 の合否の線（何が出たら S2・採る・戻す）を先に書き、知らせの数は hook 自身の記録で数える。状態の置き場（担当ごとかゲームの根ごとか）と、セッション最初の走りは指紋を取るだけ、を書く（C・D）。
