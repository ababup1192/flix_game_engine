# 絵の skill を確実に通す仕組み（案・第 4 版）

前の版は scratchpad の art-skill-gate.v1〜v3.md。レビュー 1（66 点）・2（77 点）・3（85 点）の指摘を反映した。

**このスパイクの目的（1 行）**: 知らせは過去（AGENTS の 1 行・View の remind）にも無視された。今回違うのは「時期（絵が出来た直後）」と「文が次の 1 手（rounds snap を打つ）を名指しすること」の 2 つで、これが効くかを見る。

## 事実（5 回の記録から）
| 回 | 絵を描いた担当 | skill を読んだ時と描いた時の間 | 批評の担当 | px check / snap / rounds |
|---|---|---|---|---|
| RPG 1 回目（止血前） | 主担当 | 読んで 2 分後に gen_sprites.py を Write | なし | なし |
| platformer（止血後） | 主担当 | 読んで 12 分後 | あり（wrap-up の最後に 1 回・「per the project's rule」と書いて） | なし |
| B | 主担当 | 読んで 6 分後（`fge guide 2d-pixel` の出力に skill の全文が出ていた） | なし | なし |
| C1 | 主担当 | 読んで 5 分後に読み、描いた後 PNG 7 枚 | なし | なし |
| C2 | 主担当が「並行で書く」ために絵だけの担当を立てた | 担当の最初の手が skill 5 枚を丸読み → すぐ描く | あり（担当が自分で blind 批評を立てた） | px check あり・px build --sheet あり・snap なし |

- 守った 2 回の共通点: 絵が出来た直後に「絵だけを見る場面」が来た（C2 は担当の文脈が絵だけ・platformer は終わり際の確認）。
  どちらも道具の出力に押されたのではなく、AGENTS の 1 行と手順の自発。
- 守らなかった回の共通点: 絵は gen_sprites.py（Write）→ python3（Bash）で sprite.json になる。
  Write の後の hook-art-edit は .py に何も言わず、sprite.json は Write されないので lint-sprite も走らない。
  最初に絵の話をする出力は View.flix の remind（絵を描く View を書いた時 1 回）で、sprite が出来た 10〜15 分後（B: 05:11 に描いて 05:22 に remind）。
  しかも remind の文は drawing.md を読めと言うだけで、批評の担当・sheet の PNG には触れない。
- どの回も `bin/fge px snap`・`rounds snap` は呼ばれていない（debug/history が無い）。bin/fge px check は C2 の担当が 1 回。
- ベンチの回は誰も git commit しない（c1 は setup の 3 本・c2 は 2 本のまま）。「commit 前」の門（pre-commit）は一度も走らない。
  precommit.json にも sprite.json の批評の検査は無い。実際に来る区切りは Stop / SubagentStop だけ（今は hook-flix-work が .flix の型検査だけ見る）。
- 既にある足場: hook-search-nudge（PostToolUse:Bash・担当ごとの回数で 1 回目と every 回ごとに message）・hook-flix-work の stop_hook_active の扱い・
  px build --sheet（見本の PNG・速い）・rounds snap の案内文（周ごとに必ず目に入る）。

## 注意（事実の補足）
- C2 が px build --sheet を使えたのは pxsrc 経由の道だったから（px build は pxsrc / px.star しか取らない）。python が直に書いた sprite.json の見本は rounds snap（go/internal/rounds の WriteSpriteSheet）で作る。
- 絵の置き場は assets/ と atelier/ の両方（assetGuard で AI の素材は atelier/ に書く決まり）。見張りは両方。

## 周回の単位（全案で共通）
**単位 = 「生成スクリプト 1 本（か 1 回の Write|Edit）が変えた sprite.json の束」**。C1 は 1 本で 7 枚を出す。知らせ・見本のシート・周（r1, r2…）・批評・合言葉は束ごとに 1 つ。
- **名前の決め方（hook が機械で決める）**: 取る順は ① Bash の command から `python3 <path>.py` / `python <path>.py` の最初の .py の basename（`cd x && python3 art/gen.py`・`python3 -u art/gen.py` も拾う）② 取れない（`python3 - <<EOF`・`python3 -c`・パイプ）時は、その手で変わった sprite.json が 1 枚ならそのファイル名・複数なら置き場のフォルダ名（assets・atelier）③ Write|Edit は sprite.json のファイル名。担当に付けさせない。
- **台本**: ① の時はその .py。②③ の時は束の先頭の sprite.json 自身（rounds snap の台本に渡す）。知らせの文にはどの台本かを書く。
- **束の中身 = 「その名前でこれまでに変わった sprite.json の和」に固定する**（状態の名前ごとの集合に足していく・減らさない）。r1 も r2 も同じ集合を同じ並びで 1 枚のシートに並べるので、前後を比べられる（r2 で 3 枚だけ直しても 7 枚そろえて並べる）。
- **区切り**: 同じスクリプト名で別の絵を描き始める時は `bin/fge rounds snap <名前> … --new`（rounds.go に既にある）で周を新しくする。hook は「束の中身の半分以上が前と入れ替わった」時に知らせの文へ「別の絵なら --new」と 1 行足す。
- 束の名前ごとに rounds snap の周（debug/history/<名前>）が 1 つ。askAt・maxRounds は束ごとに効く。

### rounds snap の複数枚（作り替え）
- WriteSpriteSheet（今は 1 枚の sprite.json から PNG を書く）を「画像を作る関数（image.Image を返す）」と「PNG に書く関数」に分ける。複数枚は作る関数を枚数分呼んで、**幅を最大の幅にそろえ（左寄せ・余白は背景色）縦に積んで** 1 枚にする。
- 出力に「上から順のファイル名と各コマ数」を出す（人もどの段がどの sprite.json か分かる・批評の依頼文にも入れる）。
- 2 枚以上を渡す時は全部 sprite.json に限る（PNG・WAV との混在は断る）。台本は最後の位置引数のまま。
- 費用: go の変更が rounds.go（1 関数の分割＋引数の解釈＋テスト）・既存の 1 枚の呼び方は変えない（後方互換）。1 枚の高さの上限で見本が極端に縦長になる時は 4 枚ごとに段組みにする、は実装の時に決める。

## 打ち手（第 3 版）
### 案 1: 束の指紋が変わったら、今の周に合わせた文で知らせる（go・小〜中）
PostToolUse（Write|Edit|MultiEdit|Bash）。atelier/・assets/ の *.sprite.json を mtime と大きさで先に絞り、変わった物だけ内容のハッシュを取る（安い）。hook の中では PNG を作らず、止めない。
文は debug/history/<名前> の今の周（hook が数える）で変える:
- 周が無い: 「sprite.json N 枚が変わりました。`bin/fge rounds snap <名前> <a> <b>… <台本>` で見本を作り、rN.png を Read で見る。r1 の批評は描いていない担当へ（snap の案内の依頼文をそのまま渡す）」。台本が無い時（Write で直に打った）は sprite.json 自身を台本に渡す、と文に書く。
- r1 済み・批評済み（rN.critic.md が r1 にある）: 「r2 は r1 の BLOCKING を全部直してから snap」。
- r1 済み・批評が無い: 「r1 の批評がまだです」を 1 回だけ。
- r2 以上: 知らせない（rounds の止まり方 askAt=2・maxRounds=5 に逆らわない）。
- 間引き: 同じ名前に 10 分に 1 回・最初の 1 回は必ず出す。
- 効く根拠: python3 を打った直後（B は sprite 作成の 11 分後が最初の絵の知らせだった）に、次の 1 手を名指しする。
- 費用: 応答 +1〜2 往復（snap・PNG を見る）。種類: go（go/internal/hooks に searchnudge.go と同じ形）＋ hooks.json の欄 ＋ 配る配線。

### 案 2: rounds snap の r1 に blind 批評の依頼文と brief.md を出させる（go・中）
px の新しい口は足さない（入口は rounds snap の 1 つ）。px snap（pxsrc の道）は中で rounds.Run を呼ぶので、rounds 側に足せば pxsrc の道にも出る（2 か所に書かない）。
- sprite.json の r1 を積んだ時の案内に: brief.md の雛形（お題の文は親の依頼文をそのまま写す・自分の言い換えをしない）・blind 批評の依頼文・px check の件数 1 行。
- 合言葉 = 束の指紋の先頭 8 字。依頼文に「返りの 1 行目に合言葉を書く」と書く。**印は「束の名前 × r1」に付ける**（r2 以降は批評を要らない＝SKILL.md の「r1 の 1 回」。直すたびに指紋が変わっても批評をやり直させない。合言葉の中身は r1 の指紋）。
- 返りを積む道は `rounds note <名前> <返りのファイル>` の 1 つ（rN.critic.md。測りの BLOCKING の数と S2 の印を 1 か所で読む）。
- 案内文は rounds.json の欄へ出す。LoadRules は欄が無いと止まる作りなので、新しい欄は必須にして配る rounds.json と同時に更新する。rounds.go 冒頭の WhyNot（案内の文言をコードが持つ理由）は「毎周目に入る」点はそのままなので、同じ変更で書き直す。
- 費用: 批評 1 回 2〜4 分（sonnet 1 担当）＋直しの 1 周（r2）。

### ベンチで r2 の「止めて聞く」が来た時
ベンチは依頼主がいない自走。**親が依頼文に書かず、知らせの文が周を見て出す**（drawing.md の「呼び出す側は N 周まで、と文に書かない」に従う）。具体的には: r2 を積んだら snap の案内「止めて聞く」をそのまま最終報告の末尾に積んで、r3 は描かない（`--max 2` を渡さない・案内と同じ止まり方にする）。S1 の測りも「r2 で止まったか・進んだか」を数え、比べる時は r2 まで積んだ回どうしを比べる。

### 案 3: SubagentStop を主に、「束の名前 × r1」の批評印が無ければ 1 回止める（go・S2 で入れる）
- 止めるのは SubagentStop（絵の担当の終わり）を主・Stop は補助。印は束ごとに 1 回（主と副で 2 回止めない）。stop_hook_active の 2 回目は通す。
- 止める文（直し方 1 行）: 「<名前> の r1 が批評されていません。`bin/fge rounds snap …` の依頼文で描いていない担当を 1 回立て、返りを `bin/fge rounds note <名前> <返り>` で積むと通ります」。
- 証拠は合言葉つきの自己申告。transcript は測りだけ（Claude Code の形に縛られ codex では効かない）。
- 種類: go（flixwork.go の隣）＋ hooks.json ＋ 配る配線（SubagentStop・Stop は配線済み）。

### 案 4: 絵だけの担当に分ける文（データ＋小さな go）
- データだけ（今すぐ）: hooks.json の artEdit.remind.message に批評の 1 行。ただしこれは View の .flix を書いた時（sprite の 10〜15 分後）にしか出ないので、S1 の効きの切り分けでは「知らせ」に数えない。
- go の小変更: remind を配列にし、.py の Write で中身に sprite.json の文字がある時「絵だけの担当を立て skill 5 枚を渡す（C2 の形）」を出す。

## hook の状態の持ち方
- **置き場所はゲームの根の中**: `<根>/build/art-nudge/state.json` と `log`（build/ は git に入らない・ゲームごとに分かれる・ゲームを消せば消える）。cache に置かない（根を持たせる・掃除する手間が要るため）。
- 状態: {session_id・束の名前ごとの {集合（sprite.json の一覧）・前の指紋・最後に知らせた時刻・知らせた回数・今の周・「批評なしを知らせた」印}}。
- **セッションの始まり**: hook の payload の session_id が状態の session_id と違えば新しいセッション。その最初の走りは全部の指紋を取るだけで知らせない（game-starter が持つ assets/ の sprite.json など描いていない絵に出さない）。状態の集合は引き継ぐ（前の指紋と比べる）が、「最後に知らせた時刻」は捨てて 10 分の間引きを数え直す。
- 担当ごとではなく根ごと（絵の担当が描いた後に主担当へも出る 2 通を避ける）。弱点: 描いていない方に出る。文に名前と周が入るので害は小さい。
- **log**（hook 自身が 1 行ずつ追記）: 時刻・session_id・担当（agent_id）・名前・周・文の種類・tool_use_id（payload にあれば）。1 セッションを読むには session_id で絞る。測りで jsonl の手と突き合わせる時は tool_use_id か時刻で合わせる。
- 掃除: build/ ごと消えるので別の掃除は要らない。log は 1 MB を超えたら先頭を捨てる（hooks.json の値）。
- 「r1 済み・批評が無い」は 10 分の間引きと別の数え方（印で 1 回だけ）。

## 配る配線（承認の項目）
- agents-pack/settings.json の PostToolUse は `Write|Edit`（art-edit・flix-touch）と `Grep|Bash`（search-nudge）の 2 組。新しい hook を `Write|Edit|MultiEdit|Bash` の組 1 つとして足す（PreToolUse の asset-guard と同じ並び）。
- **codex-hooks.json は PostToolUse が `Edit|Write|apply_patch` の 1 組だけで Bash の組が無い**（search-nudge も配っていない）。S1 は Claude Code だけで走るので、Codex は「Write 経由だけ配る・Bash の知らせは Codex で PostToolUse の Bash が来ると確かめてから足す」と割り切る（S1 の対象外）。
- 既に作ったゲーム（ベンチの作業フォルダを含む）への届き方: ベンチの作業フォルダは `make sync-agents GAME=<根>` で配り直してから走らせる。測りの前に seen.go の印か log の 1 行目で「hook が効いているか」を確かめる（古い settings のまま走ると S1 の「仕組みあり」が実は「なし」になる）。

## 新しい hook の口・規約データ・既存ゲームへの届け方
- 新しい口: `bin/fge hook-art-nudge`（hook-search-nudge と同じ並びで dispatch に登録）。go/internal/hooks に art nudge の実装とテスト。
- hooks.json に新しい節（例 `artNudge`）: 見る置き場 `["atelier/", "assets/"]`・suffix `.sprite.json`・間引き `throttleSec: 600`・log の上限・各周の文（r1 前・r1 済み・批評なし・別の絵なら --new）。10 分や文はコードに埋めない（hooks.json の値）。
- 既存ゲームへは `make sync-agents`（`prunetools.AddMissingHooks` が agents-pack/settings.json の新しい組を足す・settings は上書きしない）。ベンチの作業フォルダは配り直してから走らせる。
- Studio の NewGame.flix は sync-agents の出力と突き合わせる（studio-parity・今は凍結で門の外）。settings.json の中身が parity の対象かを実装の時に 1 回見る。
- Write|Edit の sprite.json では hook-art-edit（lint-sprite）と新しい知らせが同じ手で 2 通出る。知らせは「次の 1 手」だけにして重ならないようにする。

## 次のスパイクの最小の形（S1）
1. 案 1（上の 4 つの文・10 分に 1 回・最初の 1 回は必ず・止めない）。
2. 案 2（rounds snap の複数 sprite.json のシート（上の作り替え）・r1 の依頼文・brief.md・rounds note）。
3. hooks.json の remind.message に批評の 1 行。
4. Stop / SubagentStop は入れない（先に止めを入れると、守られたのが知らせか止めかを分けられない）。
5. eval.md に B・C1・C2 の 3 行を先に入れ、配り直しと hook の動作確認を済ませてから走らせる。

## S1 の合否の線（先に決める。傾きにとどめる）
前提: 1 回ずつでは幅が見えない（S1 の A/B で応答が 97→65 と動いた）ので、2 回取れなければ結論は傾き。
- **採る（S2 は入れない）**: 束ごとに r1 snap があり、かつ批評の担当が立ち、かつ人の評価が B・C1 より上（C2 に近い）。
- **S2（止め）へ進む**: 知らせが出たのに「知らせの次の 3 手に snap か批評の依頼が入った率」が低い（束が 2 つ以上あって半分未満）、または批評は立ったが rN.critic.md が積まれない。知らせが効かなかった印なので止めを足して比べる。
- **戻す**: 批評・snap は守られたが、人の評価が B・C1 と変わらない、または批評の BLOCKING を直した数が 0 で費用だけ増えた（応答・分が C2 の 1.5 倍を超える等・倍率は人が決める）。知らせの文か skill の中身（character.md 等）を見直す。
- 知らせの数が多すぎる（束 1 つに 4 回以上）時は 10 分の値を上げてから判断する。

## 測り
数える物（知らせの数・文の種類・周は hook の log（build/art-nudge/log・session_id で絞る）。それ以外は jsonl から python3 -I で抜く）:
1. 批評の担当（描いていない担当）の回数と、束の初回から何分後か。
2. 絵を Read で見た PNG の枚数（シートと場面を分ける）。
3. skill を読んだ回数と、描く 5 分以内か。
4. rounds snap・px check・rounds note の回数。知らせの次の 3 手に snap か批評の依頼が入った率（log の tool_use_id か時刻と jsonl を突き合わせて数える）。
5. 批評の返りの BLOCKING のうち直した数・直さなかった数。
6. 絵が出来てから終わりまでの応答数と分（費用）。r2 で止まったか進んだか。
人が見る物は回ごとに同じ組: 最終の sheet・debug/history/<名前>/r1.png と最終 rN.png・場面 1 枚。
人の評価: plans/art-skill-gate.eval.md。列は「回・日付・お題・仕組み（なし／知らせ／止め）・5 性質（弱・並・強）・敵が物に見えるか・批評の有無・一言」。最初から B・C1（下の線・仕組みなし・主担当が描き批評なし）と C2（目標の線・人の評価「だいぶマシ」・担当が自分で絵だけの担当を立てた上振れの 1 回）の 3 行を入れる。評価は人の段を写すだけ。

## 種類の書き方
どの案も engine/ の .flix を触らない。変更は「go の道具（go/internal/hooks・go/internal/rounds）・hooks.json・rounds.json・配る配線（agents-pack/settings.json・codex-hooks.json）」で、実装前に人の承認が要る。配る配線はゲームへ配布される物なので承認の項目を分ける。

## 人へ聞く 4 点（推しつき）
1. 配る配線に PostToolUse の知らせを足し、go の道具（hooks・rounds）を変えてよいか。推し: よい（案 1・2 だけ・止めは入れない・Codex は S1 の対象外）。
2. 批評 1 回（2〜4 分）＋直し 1 周を束ごとに払い、ベンチの時間枠に入れてよいか。推し: 払う。
3. 止める（案 3）は S1 の結果を見てからでよいか。推し: S1 は知らせだけ（合否の線は上）。
4. 批評済みの証拠は合言葉つきの自己申告でよいか（transcript は測りだけ）。推し: よい。

## 人の決め（2026-12-07）
- 次の S1 に入れる: 絵の知らせ（案 1・案 2・remind の 1 行。止めは入れない）。go・hooks.json・配る settings.json の変更を承認。批評の費用・自己申告・止めは S1 の後、は計画の推しどおり。
