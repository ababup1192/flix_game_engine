# novel-plugin 第 4 版のレビュー（3 回目・2026-12-08・opus）

対象: plans/novel-plugin.md（第 4 版）。比べた物: 第 3.1 版（`git show e9801c356:plans/novel-plugin.md`）・review1・review2・notes の末尾 2 節・save-ui-spike.notes.md・枝 aee9 の `plugins/{conversation,backlog,save-slots}` と `bench/dialogue_sample`・`templates/game-starter`・`plugins/README.md`・`plans/agent-eval-v2.md` の頭。
読むだけ（java・go・make・flix は流していない）。refactor は `outline --cached` 2 回・`search --cached` 1 回（plugin の写しは索引に無く、`outline` が「索引に無い」と返した）。`.flix` に grep を使った所: plugin 3 本の `pub def`・`Conversation` の行の一覧（索引に無いため。hook に 1 回止められ、`search` で `Tape` を引き直した）。行数は `grep -cv` で空行とコメントを除いて数えた。

## 点数: 72 / 100

形を変えた判断そのものは良い。kankan の −0.6%、既存 3 本がテンプレートと 89〜97% 同じ行、テンプレートの内訳（画面 44%・仕組み 23%）、セーブ画面のスパイク（+6 行）の 4 つの数で「既存のノベルを Plugin で減らす」が成り立たない事をきちんと示し、82 h → 26 h に絞った。Ren'Py・Dialogic と同じ所でテンプレートと Plugin を分ける線も筋が通る。
減点は 4 つ。(a) 新しい物差しの目標が、実は game-starter そのものの行数を基準にしていて緩く、比べる相手（Plugin 無し）も無い。これでは「逃げ」と言われても返せない。(b) `save-slots` が実物では `conversation` に縛られていて、§2 の「RPG のセーブ・ステージの記録」と合わない。(c) review2 の必須 2（tape）の受け持ちが、本文では「持つ」と書かれたまま、実物にも段にも無い。(d) S5 が担当 1 人・1 回で、しかも新しい 2 つ（S3・S4）を作った後に測る順番になっている。

---

## 見てほしい所への答え

### 1. 物差しの替え方は妥当か（逃げになっていないか）

**替える理由は妥当**。既存のノベルはテンプレートの写しで、自作の行が 250〜1,041 しか無い。Plugin が置き換えられるのは仕組みの 23% が上限。この形で「既存のノベルが減るか」を測っても、Plugin の良し悪しではなくテンプレートの作りを測るだけになる。

**ただし、今の目標は逃げに見える**。理由は 3 つ。
- **基準の取り違え**: §5 #1 の目標「600 行以内（dialogue_sample の実測 約 560）」は、dialogue_sample の全行。game-starter の src は 577 行（空行とコメントを除く）で、dialogue_sample は 578 行。つまり 560 の大半は game-starter に最初から在る行（dev・doc・Main など）。game-starter から**足した・変えた行**を数えると約 316 行（View +123・World +73・Controls +46・Res +19・Shots +15・E2e +14・ScreenFx 16・ほか 10）。目標 600 は実測の約 2 倍で、何を作っても通る。
- **比べる相手が無い**: 「Plugin を使うと何行・何往復か」だけでは価値が出ない。Plugin を使わずに同じ機能を足した時（自分で書く、または examples のテンプレートから写す）との差が価値。
- **#1 の中身の大半は描くコード**: 足した 316 行のうち View が 123 行。描くコードは Plugin が意図して持たない物なので、#1 は主に描くコードの量を測ってしまう。

### 2. Plugin 5 つの線と §2 の「足りない口」は汎用か

- `conversation` は汎用（RPG の NPC・チュートリアル）。良い。
- `save-slots` は**汎用でない**（必須 2）。
- `backlog` は Row が `Yarn.Line` の行と `Conversation.Mark` でできていて、「クエストログ・チャット風 UI」には使えない。会話の履歴の Plugin としては正しいので、主張の方を「会話の履歴（RPG の会話ログ）」に直す。
- `portrait-cast` は、dialogue_sample では `cast = List[String]` とコマンド 2 行（show・hide）で足りている。`screen-fx` を 28 行で外したのと同じ事が起きうる。
- `options-menu` は、`plugins/README.md` の「決めなかった候補 `menu`」（カーソルは `UiMenu.moveCursor` の 1 行・窓の重なりは各ゲームの `Phase` で足りる）と理由が重なる。汎用な芯は「設定値の一覧と範囲（DocSpec）・初期に戻す・保存」の方。
- §2 の足りない口は **kankan の試しから出た物**。kankan を書き直さないと決めた計画で、その要求を S2 に入れる根拠が弱い（例: 押し出し 6 枠・設定と既読を 1 つの `novel.json`）。さらに `openAt` は枝に既に在る（`Conversation.openAt`・コミット 3d42ed585）。

### 3. S5 の測り方で結論が出るか

出ない。担当 1 人・1 回・比べる相手無しでは、担当のばらつきと Plugin の差を分けられない。加えて、担当が dialogue_sample を読めるかどうかで「写した量」を測るのか「Plugin の使いやすさ」を測るのかが変わるのに、渡す材料が決まっていない。engine には `agent-eval` の仕組み（お題と答えを担当に見せない・「試験中」の枠 25）が既に在るので、それに乗せられる。

### 4. 見積・段の順番・門の抜け

- 順番: S3・S4（10 h）を作ってから S5 で測る形は、新しい物差しで価値を確かめる前に作る形。今ある 3 つで先に測り、その結果で S3・S4 をやるかを決める方が安く、計画の向き（測ってから決める）とも合う。
- S6 の T1・T2 が S5 の後。S5 の担当が `plugin add` の既知の穴（assets・`projectFields`・「次」の案内）で往復すると、Plugin でなく道具の穴が #4 に入る。T2（見た目の語の検査）は S3・S4 で新しく書く Plugin の前に在る方が効く。
- 門の抜けは推奨 4〜6。

---

## 必須の指摘

### 必須 1. 価値の数の基準を「game-starter からの差」に直し、Plugin 無しと比べる

- §5 #1・#2・#5 の基準を、**game-starter（3D は game-starter-3d）から足した・変えた行**（空行とコメントを除く）にする。今の dialogue_sample の実測は約 316 行（上の内訳）。§1 の表の「約 560」も同じ数え方に直す。
- #1 を 3 つに割る: ① Plugin へ繋ぐ配線（hooks・Controls の取り合い・World の欄）② ゲームが書く規則（コマンドの処理・snapshot/reset）③ 描くコード。Plugin の価値は ①＋② に出る。③ は別の欄で報告だけする。
- **比べる相手を足す**: 同じお題を「Plugin 無し」で 1 回やる（自分で書く。または examples のテンプレートから写す。どちらにするかを §6 の決めにする）。目標は差で置く（例: ①＋② が Plugin 無しの半分以下）。
- 目標の数は今の実測から取り直す（例: #1 の ①＋② は 200 行以内、#2 は 60 行以内のまま）。#5（3D で 200 行）は根拠を 1 行書く。
- 理由: 今の 600 は game-starter の 577 行を含む値で、何を作っても通る。比べる相手が無いと「軽いが価値がある」を示せない。

### 必須 2. `save-slots` を `conversation` から外す（または主張を直す）

実物の `plugins/save-slots` は `plugin.json` の `requires` が `["save", "conversation"]`。`Entry` は `mark = Conversation.Mark` を持ち、`save`・`quicksave`・`onLine` は World に `conversation` の欄を要る row で受けている。このままでは RPG のセーブ・ステージの記録には使えず、§2 の表（`save` に requires）とも食い違う。
直す形（おすすめ）:
- 枠の中身を型引数にするか、`Json` のまま持つ（`Entry[a]` か `payload = Json`）。`conversation` の戻る先を枠へ入れる小さい関数は `conversation` 側かゲーム側に置く。`onLine`（ノードへ入るたびのオートセーブ）は「オートセーブを頼む」口だけにして、いつ頼むかはゲームの hooks が決める。
- 外せないなら、§2 の「他のジャンルでの使い道」を「会話のあるゲームのセーブ」に直し、`requires` に `conversation` を書く。
- `save-slots` の「保存の束ね方（1 ファイルか枠ごとか）」は `save` の受け持ちかを決める（`save-slots` に入れると `save` と同じ事を 2 か所で持つ）。

### 必須 3. tape の受け持ちを書き直す（review2 必須 2 の行き先）

§2 の表は `conversation` が「`Tape.Marker` へ写す小さい関数」を持つと書いているが、枝の 3 つの Plugin に `Tape` は無い（`refactor search Tape --cached` で plugin の宣言は 0 件）。S1〜S6 にも作る段が無い。第 3.1 版の §4.2「付」・§4.4・§6 決め 10 は第 4 版で引き継ぐ節に入っていない。
旧テンプレートが examples へ移ると、engine の `Tape` に会話を載せる使い手と、TestTape・TestTapeCore・TestFlowVideo・tape の 3 flow が engine リポから消える。人の 12-06 の決め（テープは engine の基礎機能・セリフの注釈はどのゲームでも）とも合わない。
次のどちらかを本文に書く:
- 案 a（おすすめ）: S2 に「`conversation` の行・話し手・選択肢を `Tape.Marker` へ写す関数（約 50 行）と、それが Marker になる test を dialogue_sample に置く」を足す（+1 h）。
- 案 b: 作らない。§2 の表から消し、§7 に書き、templates-out §2.5 の表に「tape の会話の test・flow は旧と一緒に出る」と 1 行足す。

### 必須 4. S5 を比べられる形にし、S3・S4 の前に置く

- **順番**: S1 → S2 → S5（今の 3 つで測る）→ 人へ戻す → S3・S4 はやるかを S5 の結果で決める（`portrait-cast`・`options-menu` を作るかが S5 ③「使われなかった口」と詰まった所で分かる）。S3・S4 は「150 行未満なら作らない」の線を `screen-fx` と同じに書く。
- **測り方**:
  - お題は固定の文（機能の一覧と、緑の基準＝ flow 1 本が通る事）にする。
  - 条件は「Plugin あり」「Plugin 無し」の 2 つ（必須 1）。各条件で担当を 2 人ずつ、計 4 回。毎回、前の結果を知らない新しい担当にする。
  - 渡す材料を決める: 手本（dialogue_sample）を見せるか。見せる場合は「手本の写しの行」と「新しく書いた行」を分けて数える。
  - 往復の数は担当の記録（transcript）から数える。`make check` の赤だけでなく、test・flow の赤と、`plugin add` で止まった回数も数える。
  - 既存の `agent-eval` の「試験中」のお題として回せば、お題と答えを担当に見せない形がそのまま使える（`plans/agent-eval-v2.md`）。
- 見積は S5 を 8〜10 h に直す（4 回＋表）。代わりに S3・S4 が要らなければ −10 h。

### 必須 5. §2 の「足りない口」を新しい物差しから取り直す

- kankan 由来の口（押し出し 6 枠・設定と既読を 1 つのファイル・頁の積み方）は、kankan を書き直さない計画では S2 に入れる根拠が無い。S2 は「dialogue_sample と S5 のお題で要る物」と「汎用な物」だけにし、kankan 由来の物は §8 の控えに回す。
- 既に枝に在る口（`openAt`・`pointCursor`・`revealAll`・`release`・`hooks#line`・`chose`）を §2 から外し、「足りない」と「在る」を分けて書く。
- 「行が既読かを `Hooks.line` に渡す」は、既読の集合を今は `backlog` が持っている（`Backlog.isRead`）。`conversation` が既読を渡すなら、集合をどちらが持つかを決める（`conversation` が `backlog` を知る形は、`backlog` が `conversation` を requires している今の向きと逆になる）。

---

## 推奨の指摘

1. **テンプレートと Plugin の 2 つの実装**: ノベルの完成品（examples の sound-novel-starter）は自前の `WorldRead`・`Saves` を持ち続け、同じ仕組みを Plugin も持つ。2 つが別々に直る事を受け入れるのか、いつか寄せるのかを §7 か §8 に 1 行書く（例: 「寄せない。テンプレートの直しは examples 側の受け持ち」）。
2. **行数の数え方をそろえる**: §2 の 371・99・178 は全行（save-slots は今 194 行）。§1 のテンプレート 8,758 は空行とコメントを除いた数。同じ数え方だと 3 つは 274・57・121 = 452 行で、「今の 3 つで 7%」は約 5%。§1 の kankan「4,709 → 4,681」は notes の 4,721（写しを引いた値）と合わない。どちらの試しの数かを notes に書く。
3. **`backlog` の主張**: Row が `Yarn.Line` と `Conversation.Mark` なので、「クエストログ・チャット風 UI」を外し「RPG の会話ログ」にする。第 3.1 版 §1.1 の線（ノベル以外の例が 2 つ以上）で見ると 1 つしか残らない。会話の Plugin の一部として扱う理由を 1 行書く。
4. **手本の生成と門**: 第 3.1 版 §1.6 の「手本は見本 ① から生成し bench の門で毎回 check」を引き継ぐと書いたが、作る段が無い（3.1 の `make plugin-sample-regen` は §3 にあり、引き継ぐ節の外）。dialogue_sample の `src/Plugin/**` が `plugins/` の元とバイト一致かを見る門と、dialogue_sample の check・test・flow をどの門（bench の門か release か）に入れるかを S1 の緑の門に書く。
5. **§6.5 の引き継ぎ**: 冒頭で「§6.5 を引き継ぐ」と書いたが、§6.5 には S9（既存 3 本の書き直し）の人の決めが入っている。§6 #3 で S9 をやめる案を出しているので、「§6.5 のうち S9 以外を引き継ぐ」と書く。
6. **会話を 1 つ足す時のファイル（§5 #3）**: dialogue_sample では台本は `village.yarn` から `dialogue.json` を作る形で、話し手を足すと Res の欄（`elder`・`clerk`・`traveler` の shader）と shader の JSON と View が増える。「話し手が増えない会話」と「話し手が増える会話」を分けて数える。`portrait-cast` を作るかの判断にもそのまま使える。
7. **§3 の UI 部品 4 件**: 「別に相談」で良い。ただし 1（端で回り込む）は S5 の担当が描くコードで同じ所に詰まりやすいので、S5 の「詰まった所」の表にこの 4 件の欄を先に用意しておくと、相談の根拠がそのまま出る。
8. **S5 ② の 3D のお題**: 「NPC に近づいて話す」の近づく判定と、3D の上に窓を出す所は Plugin の外。#5 の行数にそれを入れるか分けるかを決める（入れると Plugin と関係の無い 3D の行が主になる）。
9. **見積の幅**: 26 h（幅 20〜34）は S1〜S4 が枝の実時間に近い事を前提にしている。必須 2（`save-slots` の作り直し）が入ると S2 は 4 h → 6〜7 h。S5 を前へ出して S3・S4 を条件つきにすると、計は約 20〜32 h になる見込み。
10. **言葉**: §0 の「仕組み（状態と規則）」は良い。§1 の「読み口」は意味が取りにくいので「状態を読む関数」で足りる。`options-menu` は見た目も窓も持たないので、`settings` の方が中身に合う（Unity・Godot とも設定値の入れ物を settings と呼ぶ）。改名するなら S4 の前に決める。
