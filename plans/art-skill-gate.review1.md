# art-skill-gate レビュー 1（読むだけ・opus）

## 点数: 66 / 100

事実の表（5 回の記録・絵が Write を通らない・commit が来ない・最初の知らせが 10〜15 分後）はよく取れていて、打ち手の筋（絵が出来た直後に知らせる・最後に 1 回止める・依頼文を道具が作る）も正しい。
減点は、案 1 の道具の選び方が実際の入力に合わない所、既存の rounds snap と役が重なる所、Stop の効き方と証拠の見積もりが甘い所、種類（engine 拡張）の書き方。

## 1. 案の筋と既存の口との重なり

### 案 1: 道具が入力に合わない（直す・最重要）
- `px build --sheet` は `<名前>.pxsrc.json|<名前>.px.star` しか取らない（go/internal/px/run.go の usage・build.go 冒頭「指定（pxsrc）を描いて target の sprite.json に書き」）。
  守らなかった回の絵は python が直に書いた sprite.json なので、px build では見本を作れない。C2 が px build --sheet を使えたのは pxsrc で描いたからと読める（notes で確かめて書く）。
- sprite.json を見本のシートにする口は既にある: `bin/fge rounds snap <名前> <sprite.json> <台本>`（go/internal/rounds/rounds.go の `WriteSpriteSheet`）。
  シートを作り、debug/history/<名前>/r1.png と台本（gen_sprites.py）を積み、次の手を出す。計画の「人が見る物」（r1.png と最終 rN.png）もこれで出る。
- 監視先: hooks.json の assetGuard で AI の素材は `atelier/` に書く決まり（Bash の生成スクリプトは止めない）。`assets/*.sprite.json` だけを見ると漏れる。`atelier/**` と `assets/**` の両方を見る。
- hook の中で PNG を作らない方が良い。PostToolUse:Bash は全部の Bash で走る（今も read-guard・search-first・search-nudge が並ぶ）。
  hook は glob と指紋だけにして（安い）、知らせの文で「`bin/fge rounds snap <名前> <sprite.json> <gen_*.py>` を打つ」と言わせる。PNG を作るのは担当の 1 手にする（担当が出力を見る＝見本の場所が目に入る）。

### 案 3: 新しい口を px に足すより rounds に寄せる
- 批評の依頼文・記録は「周回」の一部。`px critic-ask / critic-done` を足すと、`rounds snap`（周を積む）・`px snap`（pxsrc の周）・`critic-*`（批評の記録）の 3 つに散る。
  drawing.md の「絵の周回」も rounds snap に従えとだけ言っているので、入口は 1 つのままにしたい。
- 形の案: rounds snap が r1 を積んだ時（sprite.json の時だけ）に、`debug/history/<名前>/brief.md`（お題の文を書く欄の雛形）と、blind 批評の依頼文（pixel-art SKILL.md「批評は描いていない役に頼む」の手順）を案内に出す。
  返りは `rounds snap` の次の周か、小さな `rounds note <名前> <ファイル>` で `rN.critic.md` として積む。記録の置き場が debug/history に 1 つで済み、測り 4（rounds snap の回数）と同じ所を数えられる。
- rounds.json に批評の文の欄が無い（案内文は go の中）。案内文を rounds.json へ出すなら、それも同じ変更に入れる（文の直しをデータで済ませるため）。

### 案 2: 筋は良いが「どこで効くか」を書き分ける
- Stop は主担当の応答の終わりごとに来る。区切りで止めるスパイク（S1・S2…で人に返す）なら区切りごとに当たるので、人が絵を見る前に 1 回止める効果はある。
  自走で最後まで行く担当では最後の 1 回だけで、絵の後に View・場面を作り終えてからの直しになる（計画の「弱点」に書いてある通り）。
- C2 の形（絵だけの担当）では SubagentStop が絵の担当の終わりに来るので一番早く当たる。案 2 は Stop より SubagentStop を主に置く方が効く。
- 指紋の比べ方: 主担当は絵を描いていなくても（絵の担当が描いた）止まる。批評が絵の担当の中で済んでいれば記録で通るので害は無いが、記録が無い時に主と副の両方で 2 回止まる。1 つの指紋につき止めるのは 1 回（印を指紋で持つ）にする。
- stop_hook_active で 2 回目を通す形だと、担当が「時間が無いので省く」と書いて終われる。それで良い（止めすぎない）が、測り 5 に「止めた後に批評したか／何もせず通ったか」を分けて数える。

### 案 4: データで出せる分だけ先に
- 今の remind は `.flix` 1 つの suffix と pattern（描画の呼び出し 5 回）で、python の生成スクリプトには当たらない。配列化は go の小変更。
- ただし案 1 の知らせが入れば、「絵を書く前に絵だけの担当へ」は案 1 より前（生成スクリプトを書いた時）でないと意味が無い。gen_*.py の Write に当てるのは良いが、名前の決め打ち（art/gen_*.py・tools/gen_*.py）は外れやすい。中身に `sprite.json` の文字があるか（.py の Write）で当てる方が確か。
- remind.message に「批評は描いていない担当へ（/pixel-art）」を足すのはデータだけで今すぐ出せる。賛成。

### 補足の px check
- `px check <sprite.json…>` は手描きの sprite.json も取れる。知らせに件数を混ぜるのは良いが、hook の中で走らせると遅くなる。lint-sprite は sprite.json への Write の後だけ走る（artEdit.checks）ので、python 経由でも同じ検査を当てたいなら、rounds snap が sprite.json の時に px check の件数を案内に 1 行出す方が置き場として素直。

## 2. 批評の証拠: 自己申告か transcript か
- transcript を読む案は、Claude Code の transcript の形（Agent の tool_use・subagents/ の置き場）に縛られる。agents-pack には codex-hooks.json もあり、Codex では効かない。形が変わった時に黙って通る／黙って止まる。
- 自己申告は偽れるが、偽る手間（記録のコマンドを打つ）が批評を頼む手間に近いなら守られる方に寄る。
  案: r1 の案内が出す依頼文に短い合言葉（指紋の先頭 8 字）を入れ、「返りの 1 行目に合言葉を書く」と依頼文に書く。記録（rN.critic.md）の 1 行目に合言葉があれば通す。批評の担当の返りを貼らずに合言葉だけ打つのは、批評しないで済ませるより手間が多くはならないが、少なくとも「依頼文を出した」ことは確かめられる。
- 測りの方は transcript から数える（計画の測り 1 の通り）。門は自己申告、測りは transcript、と分ければ両方の弱点を補える。

## 3. 費用と「最初は知らせだけ」
- 知らせだけで入れて守られ方を見る案に賛成。理由: 止める仕組みを先に入れると、守られた理由が知らせか止めかを分けられない。案 2 は S2 以降で足す。
- ただし「知らせは過去にも無視された」（AGENTS の 1 行・View の remind）点を計画に書いておく。今回の違いは時期（絵が出来た直後）と、文が次の 1 手（rounds snap を打つ）を名指しすること。この 2 つが効くかを見るスパイクだと目的を 1 行で書く。
- 知らせの間引き: 「前回から指紋が変わった・かつ N 分以上」の N は 10 分を初期値にし、1 つの sprite.json につき最初の 1 回は必ず出す。全部の通知回数を測りに入れる（多すぎた時の判断材料）。
- 費用の見積もり: 批評 1 回 2〜4 分・sonnet の担当 1 つ分は妥当。加えて直しの周（r2）の分を足す。ベンチの時間制限がある回はその枠に入るかを先に人へ聞く。

## 4. 測りと人の評価の記録
- 測り 1〜6 は良い。足す物: 通知が出た回数（間引きの効き）、批評の返りの BLOCKING のうち直した数と直さなかった数（直さないなら批評は費用だけ）。
- C2 を基準線にする是非: C2 は「仕組み無しで担当が自分で絵だけの担当を立てた」1 回で、仕組みの効きの比べ相手としては偏る（上振れの 1 回）。
  比べ相手は 2 つ置く: 下の線 = B・C1（仕組み無し・主担当が描いた・批評なし）、目標の線 = C2（人の評価「だいぶマシ」）。eval.md の表に B・C1・C2 の 3 行を最初から入れる。
- eval.md の形: 「回・日付・お題・仕組み（なし／知らせ／止め）・5 性質（弱・並・強）・敵が物に見えるか（はい／いいえ）・批評の有無・一言」。人が見る PNG は回ごとに同じ組（最終の sheet・r1 と最終 rN・場面 1 枚）にそろえる。評価は人の段を写すだけ（担当が採点しない）に賛成。
- 1 回ずつでは幅が見えない（S1 の A/B で応答が 97→65 と動いた）。同じお題で 2 回取れないなら、結論は「傾き」にとどめると書く。

## 5. 種類の切り分け（「engine 拡張」の書き方）
- 案 1〜3 は engine/ の .flix を触らない。全部 go の道具（go/internal/hooks・go/internal/rounds、または px）と、規約データ（bin/lint-rules/hooks.json・rounds.json）と、配線（agents-pack/settings.json・agents-pack/codex-hooks.json・.claude/settings.json）。
- 計画の「engine 拡張（人に相談）」は「go の道具の変更（実装前に人の承認）」と書き直す。さらに、agents-pack/settings.json の配線はゲームへ配られる物（AGENTS の本文ではないが配布物が変わる）なので、そのことも承認の項目に入れる。
- 案 4 の文の部分と remind.message の 1 行はデータだけ。remind の配列化（suffix を複数）は go の小変更。

## 細かい点
- notes の段 3 に「測りは親への報告に書いた」とあるが、計画の末に測りの節がある。どちらが正か notes を直す。
- 知らせの文の「見本 debug/sprites-preview.png を Read で見る」は、rounds snap に寄せるなら debug/history/<名前>/rN.png に変わる。

## 直すべき上位 3 つ
1. 案 1 の見本を px build --sheet（pxsrc しか取らない）から rounds snap の sprite.json シートへ替え、監視先に atelier/ を足す。hook では PNG を作らず、知らせで rounds snap を名指しする。
2. 案 3 の新しい口（px critic-ask/done）をやめ、rounds snap の r1 案内に blind 批評の依頼文と brief.md を出させ、返りを debug/history/<名前>/rN.critic.md に積む形に寄せる。証拠は合言葉つきの自己申告、測りは transcript。
3. 案 2 は SubagentStop を主に、指紋ごとに 1 回だけ止める形にし、S1 では入れない。種類は「go の道具＋データ＋配る配線」と書き直して承認の項目に分ける。

## 次のスパイクに入れる最小の形
- PostToolUse（Write|Edit|Bash）: atelier/・assets/ の *.sprite.json の指紋が変わったら（10 分の間引き）1 回だけ「`bin/fge rounds snap <名前> <sprite.json> <生成スクリプト>` で見本を作って Read で見る。r1 の批評は描いていない担当へ（案内の依頼文をそのまま渡す）」を返す（止めない）。
- rounds snap: sprite.json の r1 で brief.md の雛形と blind 批評の依頼文（合言葉入り）を案内に出す。
- hooks.json の remind.message に批評の 1 行（データだけ）。
- Stop は入れない。eval.md に B・C1・C2 の 3 行を先に入れる。

## 人へ聞く点
- agents-pack/settings.json（ゲームへ配る配線）に hook を 1 本足してよいか。go の道具の変更（hooks・rounds）を入れてよいか。
- 批評 1 回（2〜4 分＋直しの 1 周）を毎回払ってよいか。ベンチの時間枠に入るか。
- 止める（案 2）は S1 の結果を見てからで良いか。証拠は合言葉つきの自己申告で良いか。
