# novel-plugin 第 3 版のレビュー（2 回目・2026-12-08・opus）

対象: plans/novel-plugin.md（第 3 版）・plans/novel-plugin.notes.md。読むだけ（java・go・make・flix は流していない）。
1 回目（review1・68 点）の後に引いた分は、`.flix` の refactor が 0 回（第 3 版の主張は review1 で引いた宣言で照らせた）。`.flix` に grep は使っていない。S9 の 3 本の置き場は `ls`/`find` で探した。

## 点数: 83 / 100

review1 の必須 8 は全部に手が入っており、6 つは解決、2 つはおおむね解決（残りは下の新しい必須へ移した）。
engine の部品に寄せて Plugin を 6 つ・約 1,900 行に絞ったこと、矩形をゲームが `UiFocusNav.Target` で渡す線、`fits` 述語、案 X/Y の比べ、価値の数 5 つ、S0a と S0b の分け方は、人の方針（汎用で軽い・見た目を持たない・Doc 連携・作って確かめる）によく合っている。
残る減点は 3 つ。(a) 当て直しの契約で、履歴の行・セーブ枠が「その時点の他の Plugin の状態」をどこに持つかが抜けている。(b) tape を外した結果、旧を外す時に engine の `Tape` の会話の部分を守る物が無くなる。人の 12-06 の決め（テープは engine の基礎機能・セリフの注釈はどのゲームでも）とも合っていない。(c) S9 の見積と前提が S6 と合っていない。

## review1 の必須の判定

| # | 判定 | 根拠 |
|---|---|---|
| 1 engine との重複 | **解決** | §1.1 に「engine にある物」の列が付き、`UiTypewriter`・`UiDialog`・`YarnCommands`・`UiScroll`・`Bookmark`・`Transition`・`CameraRig`・`EcsTween`・`UiFocusNav`・`UiDoc.rectsOf` に寄せた。notes の誤りも取り消した。`PropertyTween` を `EcsTween` で置き換えるかは S0b で決め、置き換わらなければ engine の相談へ回す、と書き分けてある（`Silent` で終わりの値へ飛ばすには `Clock.Time` 版が要りそうなので、ここは S0b の一番の山と見ておく） |
| 2 矩形・Doc 連携 | **解決** | §1.6 の決まり 1〜3。`interact` が `List[UiFocusNav.Target[Key]]` を受ける。折り返しは `fits`・字幅は `Char -> Float64`。案 X/Y を S0b ④で比べる。軽い残り（任意 1）: `targets` を Controls と View の両方で作るのか、World に持つのか |
| 3 当て直しの契約 | **おおむね解決 → 新しい必須 1 へ** | `Live/Silent`・`snapshot/restore`・`restoreTo` が §1.4 に入り、旧の test 4 本を S0b から流す。ただし `restoreTo: (Bookmark, w) -> w` は Bookmark しか受けないので、旧の Mark の entry（その行の時点の舞台と頁）にあたる物を、履歴の行やセーブ枠のどこに持つかが決まっていない |
| 4 入力の取り合い | **解決** | §1.3 の `(state, Consumed)` と上の層からの順、`halted` から `paceOf`、繋ぎを Controls と View の中で数える（60 行以内）。§2 の行 8・13・17 とも合っている |
| 5 同等の線の穴 | **解決** | 21 場面に `eaves`・`studio`・`invite`・`still` を足した。合格は要素の一覧の字の一致で、画素の割合は並べる順だけに使う。名前つきの test 約 50 本は同じ主張のまま写す。flow と `vocab.json` はバイト一致、`YarnCommands.Spec` を合わせた語彙の行もある。軽い残り（任意 2）: 旧が「見える物の一覧」を出せるかは S0a の作業量に効く |
| 6 価値の数 | **解決** | §4.1 に 5 つ。旧から写しただけの割合も出す。数値は §6 決め 4 で人に返す |
| 7 見積と S0 | **おおむね解決 → 新しい必須 3 へ** | 行数と時間は 1 つにそろい（約 1,900 行・約 80 h、足し算も合う）、S0a と S0b に割れ、S0b にノベル側の崩れやすい所が入った。ただし新しく足した S9 の見積が S6 と食い違う。S0b の 5 h も ①〜⑦ で重い（任意 3） |
| 8 T1・T2 | **解決** | assets は種の扱い（無ければ置く・在れば触らない）。`projectFields` は「同じ鍵は残す・配列は足すだけ・2 回流して不変」を go のテストで見る。T2 は今の `collect`・`checkDuplicateMods` を認め、残りを案内と、mod 修飾と `use` の行で見る検査に絞った。S1 は 3 h |

---

## 必須の指摘（新しい分）

### 必須 1. 履歴の行・セーブ枠が「その時点の Plugin の状態」を中身の見えない値として持つ形を決める（review1 必須 3 の残り）

旧の `WorldRead.restore` は 3 つを使う。Mark の `bookmark`（Yarn の位置と変数）、`entry`（ノードに入る直前の舞台と頁）、`stage`・`page`（その行の舞台と頁）。流し直した後、舞台と頁を Mark の値で置き換える。WhyNot のコメントに「数え足す値は当て直しの始まりに頼り、entry の無い枠では合わない」とあるとおり、**Bookmark だけでは立ち絵・背景・頁が戻らない**。
第 3 版の `restoreTo: (Bookmark, w) -> w` は Bookmark しか運ばない。`backlog` は他の Plugin の型を知らないので、行ごとに `portrait-cast`・`screen-fx`・`conversation` の頁の snapshot を誰が撮り、どこに持つかが空いている。

直す形（おすすめ）:
- `backlog` の行と `save-slots` の枠は、`Bookmark` と並べて**ゲームが渡す中身の見えない値 `Json`**（ゲームが各 Plugin の `snapshot` を束ねた物）を持つ。記録する時は `record(line, bookmark, snapshotOf(w))` のように、ゲームの関数から受ける。
- 戻す口は `restoreTo: (Bookmark, Json, w) -> w`（または `{ bookmark, entry: Option[Json], at: Json }`）にする。ノードの頭（entry）と行の時点（at）の 2 つが要るかを S0b ②で確かめる。
- 1 行ごとに Json を持つと、履歴の上限 × 行の大きさで重くなる。旧と同じく「ノードの頭だけ持ち、行は流し直しで作る」形を既定にするかを決め、§1.4 に書く。

§8 の「当て直しの契約が 3 つの Plugin をまたいで通る事」に、この Json の持ち方を足す。

### 必須 2. tape を外しても、旧を外す時に会話の tape の受け持ちが宙に浮かないようにする

第 3 版は `dialogue-tape` を外し、tape の 3 flow（`tape`・`tape_own_pace`・`tape_thanks`）と TestTape 34・TestTapeCore 7・TestFlowVideo 12 を「別計画」にした。ところが §6 決め 6 は「S8 が緑の後に旧を外す」で、S8 に tape は入っていない。このままだと旧を別リポへ移した時点で、engine の `Tape`（`Track`・`Marker`・`clipsOfTimeline`）に会話の行・話し手・選択肢を載せる使い手と、それを見る test・flow が engine リポから消える。
また、人の 12-06 の決め（memory: テープは engine の基礎機能。どのゲームでもオブジェクト選択・セリフ・音の注釈。ノベルは部品へ）は、**セリフの注釈がノベル以外にも付く**ことを前提にしている。外す理由の「2 つ目の使い手が同じ使い方の言い換え」は、この決めとかみ合っていない。

直す事（どちらかを §6 の決めとして人に返す）:
- 案 a（おすすめ）: Plugin は作らず、`conversation` が「今の行・話し手・選択肢」を `Tape.Marker`／clip に写す小さい関数（約 50 行、`writeTape` は呼ばない）を持つ。見本 ① と ② が `Tape.Table` へ足す。`tape` の 3 flow は engine の S2 の後でよいが、TestTapeCore 相当（行が Marker になる）は S2〜S6 で見本に置く。
- 案 b: tape を別計画のままにするなら、§6 決め 6 の「旧を外す時期」を、その別計画の段が緑になるまで待つ（または旧の tape の 3 flow と test を baseline と一緒に控え、外した後に何が守らなくなるかを templates-out §2.5 の表へ 1 行足す）。

### 必須 3. S9 の見積と前提を S6 とそろえ、S0a で置き場・版・元の形を確かめる

- **見積の食い違い**: S6（旧 12,845 行のノベルを Plugin の上に組み直す）が 14〜18 h なのに、S9 は同じ種類の作業を 1 本 4〜6 h で 3 本としている。3 本が旧のテンプレートから作った作品なら、1 本の書き直しは S6 に近い（Plugin と手本がある分は減るが、作品ごとの演出・画風の差が増える）。S9 の 1 本の見積を S6 の実測から出す形にし、今の数は「S6 の 1/3〜1/2 と見込む」など根拠を書く。15 h のままなら、3 本のうち 1 本を全部・2 本は主な画面と演出の 2〜3 か所だけ書き直す、のように範囲を絞る。
- **前提が書かれていない**: 3 本は engine リポに無い（手元の `novel-game-shelf/dist/works/` には `kankan`・`haioku` の書き出しだけがあり、src は無い。`calamity-dragon-bride` は見当たらない）。§6.5 の「リポジトリにある既存のノベル」は別の private リポを指すはず。S0a に次を足す。
  - 各リポの場所。
  - 使っている engine の版と、旧の sound-novel-starter から作ったか（作ったなら、どの版の写しか）。
  - src の行数とファイル数。
  - 画風・演出で Plugin の線に乗らなそうな所の当たり。

  engine の版が古ければ、版を上げる手間を S9 の外に分けて書く。
- **扱い**: private リポの書き直しは、元の main を触らず枝か一時の写しで行い、push しない。engine リポへは結果の表だけ置く（コードと絵は持ち込まない）。この 2 点を §5 の S9 の行に書く。java・make は同時に 1 人なので、「3 本とも 1 本ずつ別の担当」は**順に**走らせると明記する。
- 価値の数 5（中央値で 20% 減・作れなかった所 1 本 3 つ以内）は、元の作品の行数が S0a で分かってから人と合わせる、と §6 決め 4 に書く。

---

## 任意の指摘

1. **`targets` の置き場**: `interact` も `View.frame` も同じ `List[UiFocusNav.Target[Key]]` を読む。Controls と View がそれぞれ作ると、計算が 2 回になり、片方だけ直してずれる元にもなる。手本では「`targets` を作る関数を 1 つにし、両方がそれを呼ぶ」か「前のコマの `targets` を World に持つ」のどちらかに決めておく（案 Y なら `UiDoc.rectsOf` が 1 つの出どころになる）。
2. **要素の一覧の控え（S0a）**: 「見える物」（話し手・行の数・ルビの数・選択肢・立ち絵の鍵・背景の鍵）を旧が今の probe か tape の `ScreenObject` で出せるかを、S0a の最初に確かめる。出せなければ、旧のテンプレートに一覧を書き出す小さいコードを足す作業（1〜2 h）が S0a の 3 h に入っていない。
3. **S0b の 5 h**: ①〜⑦（row と `Clock` の型引数、ノベルの待ち 3 種＋ロールバック＋Silent、Consumed、案 X/Y 各 30 分、`PropertyTween` と `screen-fx` の要否、配線の実測、API 案 6 つ）は 5 h に収まりにくい。6〜8 h に広げるか、⑥と⑦を S2 の頭へ回す。
4. **`conversation` の行数**: §1.1 の内訳は 400＋50＋60＝約 510 行、§1.2 は約 450 行。どちらかにそろえる（合計の 1,820〜1,900 にも効く）。
5. **語**: §1.1 の「engine の `ls` 的な確かめ」は読みにくい。「engine にある物の確かめ方」で足りる。`conversation` の根拠に Unity の「Dialogue System」を挙げているが、これは外の asset の名前。Yarn Spinner の `DialogueRunner`・Ink の会話でも通る語なので、根拠は「Yarn・Unity の会話系で通る語」くらいに留める。
6. **`screen-fx` を外した時の行き先**: 150 行未満なら「`conversation` のコマンド例＋ゲーム側」とある。その時、行 4・10 の受け持ちと TestStageEffects・TestPropertyTween の写し先（見本 ②）も表で書き換わる、と §4.2 に 1 行足す。
7. **価値の数 2（旧の 60% 以下）**: 見込みの 7,000〜8,000 行は 55〜62% で、目標の線の上にある。S0b の配線の実測と案 X/Y の結果で見込みを直し、線を越えそうなら S6 の前に人へ戻す、と書くと S6 の途中で詰まらない。
