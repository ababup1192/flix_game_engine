# 会話・ノベル向けの汎用 Plugin の計画（第 3.1 版・2026-12-08）

状態: 計画のみ（コード・門は触っていない。java・go・make・flix は流していない）。Flix・go の形は全部「未確認」。引き継ぎは plans/novel-plugin.notes.md。第 3 版は plans/novel-plugin.review1.md（68 点・必須 8）、第 3.1 版は plans/novel-plugin.review2.md（83 点・必須 3）を受けて直した。
元: plans/templates-out.md §4・§7 #9、plans/novel-tape-plugins.md、plans/plugin-row-contract.md、plugins/README.md。

## 第 3 版の直しの対応

| 指摘 | 直し | 場所 |
|---|---|---|
| 必須 1 engine との重複 | engine にある物の列を足し、Plugin の持つ物と行数を引き直した（7 → 6 Plugin・約 2,750 → 約 1,900 行）。`stage-fx` は engine の `Transition`・`CameraRig`・`EcsTween` に寄せて薄くし、`screen-fx` へ | §1.1・§1.2・§2 |
| 必須 2 矩形を Plugin が計算しない | Plugin は項目の論理の一覧だけ返し、矩形はゲームが渡す `UiFocusNav.Target`。折り返しは述語 `fits`。Doc 連携は案 X（RawDraw）対 案 Y（`UiDoc`・`UiStore`）を S0b で 30 分ずつ比べる | §1.6・S0b |
| 必須 3 当て直しの契約 | `Live/Silent`・各 Plugin の `snapshot/restore`・`restoreTo` を関数で受ける | §1.4 |
| 必須 4 入力の取り合い | 各 `interact` が `(State, Consumed)` を返し、ゲームの `Controls.update` が上の層から順に呼ぶ。配線は Controls と View の中で数える | §1.3 |
| 必須 5 同等の線の穴 | 場面を 21 枚に（`eaves`・`studio`・`invite`・`still` を足す）。画素の割合は並べる順だけに使い、合格は要素の一覧の字の一致。旧の名前つき test 約 50 本は同じ主張で全部写す。flow 7 本と `vocab.json` はバイト一致 | §4.1・§4.3 |
| 必須 6 「軽いけど価値がある」を測る数 | 数を 5 つ決めた | §4.1「価値」 |
| 必須 7 見積と S0 | 行数・時間を 1 つにそろえ（Plugin 約 1,900 行・約 80 h）、S0 を S0a（控え）と S0b（試し）に割り、試しにノベルで崩れやすい所を入れた。S6 は実測で直す前提を明記 | §0・§5 |
| 必須 8 T1・T2 | assets は「無ければ置く・在れば触らない」。T2 は今の `collect`・`checkDuplicateMods` を残し、字の検査は mod 修飾と `use` の行で見る | §1.5 |
| 任意 1 名前 | `dialogue-flow` → `conversation`（engine の `Flow` と重ならず Unity の Dialogue System の語）・`stage-fx` → `screen-fx`・`system-menu` → `options-menu`。`backlog`・`portrait-cast` は据え置き | §1.2 |
| 任意 2 確認の窓の束ね | **`Ask`（はい/いいえの状態）は `options-menu` が持つが、`save-slots` は requires しない**。`save-slots` は「上書き・削除は確認が要る」という要求を返し、ゲームが `Ask` か自前の窓へ繋ぐ（RPG でセーブ画面だけ欲しい時に設定画面が付かない） | §1.2 |
| 任意 3 ノベル寄りの物 | 頁の積み方は引数（既定は 1 行ずつ）・待ちは `YarnRunner` の上に薄く。見本 ① で使わない口が 3 割を越えたら分ける合図 | §1.2 |
| 任意 4 dialogue-tape | **外す**。2 つ目の使い手が同じ使い方の言い換えで、engine の `Tape` の S2（`writeTape`）が索引に 0 件。tape の 3 flow は S2 の後の別計画 | §1.1・§4 |
| 任意 5〜10 | 手本は見本 ① から**生成**し bench の門で check する（手で写さない）・State の `Clock` 型引数を S0b で見る・見本 ② の写真を縮めた版を §6 の代替に・tape flow は段ごとに書き分け・`fits` の test を見本に置く・§2 に engine の口を足した | §1.6・§1.4・§6・§4.3 |
| 人の決め 12-08（S9） | S9 は kankan・haioku・calamity-dragon-bride の 3 本（curse_chat は外す）。段の表と見積に入れた | §5・§6.5 |

| 第 3.1 版 review2 必須 1 履歴・セーブ枠の中身 | `restoreTo: (Bookmark, Json, w) -> w`。Json はゲームが各 Plugin の `snapshot` を束ねた物で、**ノードの頭だけ**持つ（行は `Silent` の流し直し）。行ごとは S0b で足りない時だけ | §1.4 |
| 必須 2 tape | 案 a を本文へ: `conversation` が行・話し手・選択肢を `Tape.Marker` へ写す小さい関数（約 50 行）を持つ。tape の test・flow が engine に残る形を書いた。案 b は §6 の代替 | §1.1・§4.2・§4.4・§6 |
| 必須 3 S9 | 見積を S6 の実測の比で出し（1 本全部 ＋ 2 本は主な画面と演出）、3 本は GitHub の ababup1192/ の 3 リポを S0a で確かめる。枝で書き直し push しない・java は 1 本ずつ | §5・§6.5 |
| 任意（安い物） | `conversation` 約 500 行にそろえ、`targets` を作る関数を 1 つにし、S0b を 6 h に、価値の数 2 は S0b の後に見込みを直す | §1.2・§1.6・§5 |

## 0. 結論

人の決め（12-08）: sound-novel-starter は private の別リポへ移す。代わりに `game-starter` ＋ `plugins/` で作る。方針は「今のノベルを完全再現する Plugin ではなく、いろんなノベルや他のジャンルでも使える、汎用で軽いけど価値のある Plugin に分ける。バランスが重要」。さらに「Plugin には見た目のコードを入れない。見た目を組むための数値やデータを返す・Doc と連携する仕組みに留める」。

- Plugin は **6 つ**、合計約 1,950 行（幅 1,750〜2,250・1 つ 200〜500 行）。`conversation`（台詞の流し＋選択肢）・`backlog`（履歴と戻る）・`portrait-cast`（立ち絵の並び）・`screen-fx`（背景の入れ替えと画面の演出）・`options-menu`（設定＋確認の状態）・`save-slots`（セーブ枠。既存 `save` を使う）。
- **engine に既にある物は Plugin に作らない**（§1.1）: `UiTypewriter`・`UiDialog`・`RichText.wrapLinesBy`・`YarnCommands.Spec`・`UiScroll`・`YarnRunner.Bookmark`・`Transition`・`CameraRig`（揺れ・寄り）・`EcsTween`/`Curve`・`UiFocusNav`・`UiDoc.rectsOf`（いずれも `refactor outline --cached` で実在を確かめた）。Plugin は**それらの上に「ゲームの規則」を足すだけ**。
- **見た目のコードも、矩形（レイアウト）の計算も Plugin に入れない**。Plugin は項目の**論理の一覧**（何番目・選べるか・選んでいるか・値）と規則（`step`・`interact`）だけを持つ。矩形はゲームが渡す（`UiFocusNav.Target`）。
- engine の pub は足さずに済む見込み（必須 0・保険 1）。足すのは `bin/fge plugin` の道具の小さい直し（§1.5）。
- 「遜色ない」は完全再現でなく、**照合表 22 行が Plugin＋ゲーム側で作れる・主な 21 場面と e2e の流れが同等・「軽いが価値がある」の 5 つの数が目標内**（§4.1）。35 枚の差 0 は求めない。
- ノベル以外の見本 `bench/dialogue_sample` を先に作り、同じ Plugin が使えるのを確かめる。
- 評価の段 S9: 既存ノベル 3 本（kankan・haioku・calamity-dragon-bride）を書き直し、減る行数・使い勝手・自由度を表にする。
- 見積は **約 82 h**（S0〜S8 約 64 h・S9 約 15 h・レビュー約 4 h。幅 72〜98。推測で実績は無い）。

## 1. Plugin の切り方

### 1.1 候補ごとの判定（入れる／ゲーム側に残す／engine に既にある）

線の引き方: 「ノベル以外の例が 2 つ以上」かつ「engine の部品の上に足すだけで 150〜450 行」の物を入れる。薄すぎる物（engine で足りる・ほぼ 1 関数）も、ノベルにしか効かない重い物も入れない。engine にある物の確かめ方: 下の「engine にある物」は `bin/fge refactor outline src/engine_world/<F>.flix --cached` で宣言を読んだ物（`UiWidget.selectionMoveSkipping`・`UiMenu.moveCursor` は第 2 版のレビューが確認）。

| 候補（今のファイル・行数） | engine にある物 | 判定 | Plugin に残る物 |
|---|---|---|---|
| 台詞の字送り・全部出す・頁（`WorldRead` 816・`Page` 134・`NovelBeat` 320・`Talk` 106） | `UiTypewriter`（`Reveal`・`step`・`skip`・`visibleCount`）・`UiDialog`（`Dialog`・`openWith`・`step`・`advance`・`visibleBody`）・`RichText.wrapLinesBy`・`YarnRunner` | **入れる `conversation`** | 「いつ送るか」の規則（既読・オート・スキップ・選択肢の後の止まり）・Yarn の出来事を状態へ反映・待ち 3 種（`YarnRunner.waitUntilOf` の上）・コマンド受け口（`Live/Silent`）。約 400 行（下の tape の写しは別に 50 行） |
| 選択肢のカーソル・条件つき（`WorldRead.pick`・`moveChoice`） | `UiWidget.selectionMoveSkipping`・`UiMenu.moveCursor`・`clampIndex` | **`conversation` に含める** | 選べる行の判定と Yarn への返事だけ（約 50 行） |
| 演出コマンドの表（`Commands` 791） | `YarnCommands.Spec`・`spec`・`parse`・`toJson`（`vocab.json` と同じ表） | **分けて各 Plugin へ** | 各 Plugin が自分の `Spec` の一覧と処理を差し出す。受け口は `conversation` に含める（約 60 行） |
| バックログ・ロールバック（`WorldLog` 54 ほか） | `UiScroll`（`visibleRows`・`stepRow`・`moreAbovePx`）・`YarnRunner.Bookmark`・`bookmarkOf`・`bookmarkToJson`・`Timeline.PlaybackLog` | **入れる `backlog`** | 履歴の記録（最大件数）・そこへ戻る・1 つ前に戻す（ブックマークと `restoreTo` の呼び出し）。約 180 行 |
| 立ち絵の並び（`Cast` 459・`CastDoc` 243・`PortraitDoc` 77） | `EcsTween`（キーごとの tween）・`Curve.ease` | **入れる `portrait-cast`** | 枠の状態・出す/消す・表情・位置・滑り・動かす・話し手を明るく・コマンドの `Spec`。約 350 行（凝った `attach.bg` などはゲーム側） |
| 背景の入れ替え・覆い・揺れ・寄り（`PropertyTween` 206・`Backdrop` 68・`ViewStage` の演出） | `Transition`（`Kind`・`Cover`・`Progress`）・`CameraRig`（`ShakeSpec`・`addTrauma`・`tick`・`shakeOffset`・`centerOn`）・`EcsTween`/`Curve` | **入れる `screen-fx`**（薄いので S0b で再確認） | 背景を 2 つの鍵で入れ替える状態・覆いと揺れと寄りを engine の部品へ繋ぐ状態・コマンドの `Spec`。約 220 行。**S0b で 150 行未満になったら Plugin にせず、`conversation` のコマンド例＋ゲーム側にする** |
| 設定の状態と入力（`WorldSettings` 140・`Saves.Config`） | `UiWidget`・`UiMenu`・`AudioMixer`・`AudioFade` | **入れる `options-menu`** | 設定項目の一覧と値の範囲（DocSpec）・スライダーと切り替えの入力・初期に戻す・`Ask`（確認の窓の状態。約 60 行）。約 300 行 |
| セーブ枠の一覧（`Saves` 394・`WorldSaves` 136） | `UiSlots`・`UiScroll` | **入れる `save-slots`**（`save` に requires） | 枠・ページ・クイック・オートの状態と規則・上書き/削除は確認が要るという**要求**を返す。約 300 行 |
| テープの会話の注釈（`TapeDialogue` 217） | engine の `Tape`（`Marker`・`Track`・`clipsOfTimeline`。型名は S0b で outline で確かめる）・`writeTape` は未 | **`conversation` に小さい関数を持たせる（案 a）** | 今の行・話し手・選択肢を `Tape.Marker` へ写す関数（約 50 行。`writeTape` は呼ばない・Plugin を別に作らない）。12-06 の人の決め「セリフの注釈はどのゲームでも」に合う |
| 払い・タップの選択肢と案内（`Gate` 91・`Gesture` 76・`Hint` 233） | — | **ゲーム側に残す** | 他の使い手が無い。2 つ目が出たら昇格 |
| 画面の寸法（`Layout` 563・`Rail` 168・`SmallScreenDoc`・`RailDoc`） | `UiDoc`・`Flex`・`UiLayout` | **ゲーム側に残す** | 画面の作りそのもの |
| ルビ・字の配置・窓 | `RichText.place`・`Ruby`・`UiDialog` | **engine に既にある** | ゲームが呼ぶ |
| 音の振り分け（`MixerDoc`・`SoundLength`） | `App.withAudio`・`withSustained`・`withMixer`・`AudioMixer` | **ゲーム側に残す** | 音量の値だけ `options-menu` |
| タイトル・クレジット・ストーリーの Doc | — | **ゲーム側に残す** | 作品の中身 |

### 1.2 6 つの表

名前は業界の語に寄せた: `conversation`（Yarn・Unity の会話系で通る語。`dialogue-flow` は engine の `Flow`＝e2e の手順書と語が重なるので避けた）・`screen-fx`（「stage」は面・レベルの意味が先に来るので避けた）・`options-menu`（VN 用語の「system menu」より一般）。`backlog`・`portrait-cast` は据え置き。

| Plugin | 持つ物（行数） | requires | 誰が使うか（ノベル以外） | ゲームが自分で書く所（描くコード以外） |
|---|---|---|---|---|
| `conversation` | §1.1 のとおり。約 500 行（頁の積み方は引数で既定は 1 行ずつ・待ちは `YarnRunner` の上に薄く） | なし | ① RPG の NPC の会話 ② チュートリアルの案内 ③ ショップの店員（買う/やめる） | 台本・窓の置き場・話し手の見せ方 |
| `backlog` | 約 200 行 | conversation | ① RPG の会話履歴 ② クエストログ ③ チャット風 UI | 開くキー |
| `portrait-cast` | 約 350 行 | なし（`conversation` があればコマンド表を足す） | ① RPG の顔絵 ② 出撃前の会話 ③ カードの対戦相手の絵 | 人物の絵・位置の表（Doc） |
| `screen-fx` | 約 220 行 | なし | ① ステージ切り替えのフェード ② カットシーン ③ 3D の画面揺れ | 背景の絵・時間帯の色・粒の表 |
| `options-menu` | 約 300 行 | なし | ① どのゲームのオプション ② 「本当にやめますか」 ③ アクションの音量・全画面 | 項目の一覧・音量を mixer へ繋ぐ 1 行 |
| `save-slots` | 約 300 行 | save | ① RPG のセーブ画面 ② ローグライクの中断セーブ ③ ステージ選択の記録 | 保存する値と JSON（`save` の 2 関数）・枠の中身の字 |

合計 **約 1,870〜1,950 行**（幅 1,750〜2,250）。見本 ① で `conversation` の口が 3 割以上使われなければ、ノベル寄りの口を分ける合図にする。

### 1.3 配線の量と入力の取り合い

- `App.game` が受ける update と view は 1 つずつなので、繋ぎは `Game.flix` ではなく**ゲームの `Controls.update` と `View.frame` の中**に入る。数えるのもそこ。
- **入力の取り合い**: 各 Plugin の `interact(frame, targets, state)` は `(state, Consumed)` を返す。ゲームの `Controls.update` が**上の層から順に**（確認の窓 → 画面（設定・セーブ枠・履歴）→ 選択肢 → 本文）呼び、食われたら止める。並びは手本の Controls に書く。
- 時計を止める条件（`paceOf`）も同じ表に入れる（`conversation` が受ける `halted: Bool` を、ゲームが各 Plugin の「開いている」から作る）。
- 目標: 6 つ全部で `Controls` と `View` の繋ぎは **合計 60 行以内**（§4.1 の価値の数）。S0b で見本の長さを測る。

### 1.4 型の繋ぎ方と当て直しの契約（S0b の試しで確かめる）

- 遊びの状態 `World` はゲームの型。各 Plugin は自分の `State`（record）を持ち、ゲームの World が欄に入れる。関数は World を名指さず、row 型（plugin-row-contract の案 R'-ctx）か取り出し・書き込みの組で受ける。`Clock.Time[c]` の型引数 `c` を持ったまま row で繋がるかも S0b で 1 行見る。
- **当て直し（ロールバック・ロード）の契約**: 旧の `WorldRead.restore` は、ブックマークから流し直し、通ったコマンドを `Silent`（音・合図・tween を飛ばす）で全部に流して、舞台と頁を Mark の値で置く。新しい形では
  1. コマンドの処理は `Live`/`Silent` の区分を受ける（`conversation` の受け口が渡す）。
  2. 各 Plugin は `snapshot(state): Json` と `restore(json, state): State` を差し出す。束ねる・戻すのはゲームの World。
  3. `backlog` の行と `save-slots` の枠は、`Bookmark` と並べて**ゲームが渡す中身の見えない値 `Json`**（ゲームが各 Plugin の `snapshot` を束ねた物）を持つ。記録は `record(line, bookmark, snapshotOf(w))` のようにゲームの関数から受け、戻す口は `restoreTo: (Bookmark, Json, w) -> w`。他の Plugin の型は知らない。
  4. **持つのは「ノードの頭（entry）」の Json だけを既定**にし、行の時点の舞台と頁は、旧と同じく**そのノードの頭から `Silent` で流し直して作る**（おすすめ。理由: 旧の `restore` と同じ形で旧の test が守る・1 行ごとに持つと履歴の上限 × 行の大きさで重い）。S0b ②で、流し直しだけで立ち絵・背景・頁が旧と同じに戻る事を確かめ、戻らなければ行ごとの Json（`at`）を足す。
  旧の test `testRollbackOverAChoiceUndoesItsVariables`・`testLoadingRestoresPlaceAndStage`・`testRollbackWorksOnLinesReplayedByALoad`・TestCast の部分セーブの test を同じ主張で S0b から流す。
- 描く元（`Res`）と Doc: DocSpec の宣言を各 Plugin が差し出す（速さ・件数・色の鍵など）。

### 1.5 道具（`bin/fge plugin`）に足す物（小さく）

- **T1（assets と `projectFields`）**: Doc の既定 json は**ゲームが値を直す物**なので、`plugin add` は assets を「**無ければ置く・在れば比べず触らない**」（種）にする（src・test は今と同じ「元と違えば止まる」）。`projectFields` は、同じ鍵が既にあれば残して止めない・`editor.resources` のような配列は足すだけで同じ id は足さない・**2 回流して何も変わらない**事を go のテストで見る。requires の親を足す時にも同じ。
- **T2（置き方の案内と見た目の検査）**: 今の `go/internal/plugins/add.go` の `collect` は既に `src/Plugin/**` を辿り、`checkDuplicateMods` が mod 名の重なりを止めている（第 2 版の「1 本を想定」はレビューの指摘どおり半分誤り）。残るのは、複数ファイルの時の「次」の案内（`mainMod`）と、**見た目の語の検査**: `plugins/*/src/**` で `RawDraw.`・`Scene.`・`Scene3d.`・`Sprite.`・`PxSprite`・`Render.`・`SortingLayer.`・`ZBand.` の**mod 修飾と `use` の行**を止める（字の部分一致にしない。`SceneName` やコメントに当たらない）。案 Y（`UiStore` の道）を採った時の `UiStore` の扱いは S0b の後に決める。
- T3（任意）: 「次」の出力に Controls と View の繋ぎの例。
見積: 約 3 h（S1）。

### 1.6 見た目のコードを Plugin に入れない線（人の決め 12-08）と矩形・字幅の受け方

**Plugin が持つ物**: 状態・規則（`step`・`interact`）・見た目を組むための**論理のデータ**・DocSpec の宣言。**持たない物**: 描くコード（`RawDraw`・`Scene`・`Sprite`・`Render` 系）と、**矩形（どこに何 px で置くか）の計算**。矩形はゲームの見た目の決めそのもの（縦横・小画面でも変わる）で、Plugin に入れると `layout` の引数が増え続ける。

| Plugin | 返すデータ（論理の一覧） | ゲームが描く物（描くコードの目安・行） |
|---|---|---|
| `conversation` | 今の行（話し手・本文）・見せる字数（`UiTypewriter` の `visibleCount`）・頁の行の一覧・選択肢の一覧（i・本文・選べるか・選んでいるか）・送り印を出すかの印 | 窓・字・ルビ・選択肢の枠・送り印（120〜200） |
| `backlog` | 履歴の行の一覧（話し手・本文・戻れるか）・開いた位置 | 履歴の枠・行の字（60〜100） |
| `portrait-cast` | 枠ごとの位置の**名前**・大きさ・透明度・表情の鍵・明るさ・重なり順 | 鍵から絵を引いて貼る（60〜100） |
| `screen-fx` | 背景の入れ替えの進み 0〜1 と前後の鍵・覆いの濃さ・揺れの量・寄りの倍率と中心（`Transition.Cover`・`CameraRig` の値そのもの） | 2 枚を混ぜる・覆いを塗る・変換に掛ける・ぼかしと時間帯のシェーダー（80〜150） |
| `options-menu` | 項目の一覧（鍵・値・範囲・選んでいるか）・`Ask` の状態 | 設定の絵・確認の窓の絵（120〜200） |
| `save-slots` | 枠の一覧（番号・日時・場所・抜粋・空きか）・ページ | 枠の絵・サムネ・ページの印（100〜150） |

**決まり**
1. **当たりの矩形はゲームから受ける**: Plugin の `interact` は `List[UiFocusNav.Target[Key]]`（ゲームが `UiDoc.rectsOf` か自前のレイアウトから作る。キーは Plugin の項目の鍵）を受け、`UiFocusNav.update`・`hitTest` で決める。**描く側も同じ `targets` を読む**ので、ずれない。`targets` を作る関数は**ゲームに 1 つだけ**置き、`Controls` と `View` の両方がそれを呼ぶ（2 か所で作らない）。
2. **折り返しは述語**: Plugin は字幅を測らず、`fits: List[Line] -> Bool`（入るか。ルビの段・字の大きさ・字間は述語の中に閉じる。旧の `Page.show` と同じ形）を受ける。字幅が要る所は engine に合わせて `Char -> Float64`。
3. **Doc 連携 — 案 X と案 Y を S0b で 30 分ずつ試して比べる**: 案 X はゲームが `RawDraw` で描く。案 Y はゲームが窓・選択肢・履歴・設定・枠を `*.ui.json` で書き、Plugin の論理データを `UiStore` の道（`UiDialog.apply`・`UiSlots.fill`・`UiMenu.applyHighlight`）へ流す 1 関数をゲームが持つ。比べるのは見本 ① の描くコードの行数と、見た目を変える時に触る場所。案 Y が通れば描くコードは大きく減る見込み。
4. 見た目に近い値（窓の濃さ・字の段階）は DocSpec の値として宣言してよいが、絵を組む処理は持たない。

**ゲーム側が毎回書く描くコードの目安**: 6 つ全部で約 480〜800 行（案 Y なら減る）。1 Plugin 200 行を越えたらデータの返し方を見直す。**手本**: 見本 ① の描くコードを agents-pack の guide の「写して直す手本」にする。**手で写さず、見本 ① から生成し bench の門で毎回 check する**（写しが engine の変化に追いつかない問題を繰り返さない）。説明は 3 か所だけ（§6.5）。

## 2. engine の口

使う口は今の engine に全部ある（実在を確かめた物）: `App.withHudView`（`App.flix:406`）・`withLetterboxView`（`:413`）・`addClock`・`withMixer`（`:439`）・`withLoadWait`（`:614`）・`withCloseRequest`（`:458`）・`withFullscreen`（`:641`）・`App.withAudio`・`withSustained`・`Resources.With`・`UiTypewriter`・`UiDialog`・`UiScroll`・`UiFocusNav`・`UiDoc`・`UiStore`・`UiSlots`・`UiMenu`・`YarnRunner`（`Bookmark`）・`YarnCommands`・`Transition`・`CameraRig`・`EcsTween`・`Curve`・`RichText`・`Timeline`・`AudioMixer`。

| 第 1 版の「要」 | 受け持ち | engine の口が要るか |
|---|---|---|
| 5 view の乗っ取り | Plugin は絵でなく論理データを返し、**描くのはゲームの `View.frame`**。ゲームが `App.withHudView` へ渡す | 不要 |
| 8 input | 各 `interact` が `(State, Consumed)` を返し、ゲームの `Controls.update` が順に呼ぶ（§1.3）。払い・タップはゲーム側 | 不要 |
| 9 mixer | `options-menu` が音量の値を持ち、ゲームが `App.withMixer` へ 1 行 | 不要 |
| 13 timeScale | `conversation` の `halted` を受け、ゲームが `addClock` の `paceOf` へ繋ぐ | 不要 |
| 16 save | `save-slots` が `save` に requires | 不要 |
| 17 exclusive | `Ask` の状態＋`Controls.update` の順（確認が最上位） | 不要 |
| 21 web の起動順 | 値は `projectFields`・繋ぐ 3 行はゲームの Main | 不要 |

engine の口の案: **必須 0・保険 1**。保険案 A（`Resources` の部分の口）: `Resources.With[res, w]` を row で受けられず、取り出し・書き込みの組が読めなくなる時だけ。Plugin が自分の `(res, state)` の部品をゲームの `(res, world)` へ埋める口（Bevy の SubApp に近い）。代替: 組を渡す。**S0b で row が通れば出さない**。
もう 1 つ、S0b で `PropertyTween`（旧の `Clock.Time` の鍵つき表）が `EcsTween`（`dt` と `(k, c)` の鍵）で置き換わるかを決める。置き換わらず `Clock.Time` 版が要るなら、Plugin に写す（約 100 行）か、engine の `EcsTween` に `Clock.Time` 版を足す相談に出す。

## 3. 作る見本（2 つ）

| 見本 | 置き場 | 組み合わせる Plugin | ゲーム側の量（見込み） | 役目 |
|---|---|---|---|---|
| ① `bench/dialogue_sample`（**先に作る**） | bench | conversation・backlog・portrait-cast・options-menu・save-slots（save） | 約 700〜1,000 行（うち描くコード 約 400〜600 行）・yarn 2 本（村の会話＋選択肢・ショップの「買う/やめる」） | ノベル以外でも同じ Plugin が使える確かめ。ノベルの語彙を Plugin に入れていない事の見張り |
| ② `bench/novel_plugin` | bench | ① ＋ screen-fx | 約 7,000〜8,000 行（旧 12,845 行から Plugin に出る約 1,900 行ほかを引く。描くコード約 2,100 行は旧から写す。**S0b の後に実測で直す**） | 照合表 22 行の機能とその場面。旧の置き換え |

作り方: `bin/fge new` → `plugin add`（requires の親を同じ流れで足す）→ ゲーム側だけ書く。Makefile に `make plugin-sample-regen`（一時の場所で流し、`src/Plugin/**`・`test/**` が置いた物とバイト一致を見る）。② の assets（約 6.5 MB）は §6 の決め 2。

## 4. 「遜色ない」の確かめ方（完全再現でなく「同等」）

### 4.1 同等の線と「価値」の数

| 区分 | 求める | 求めない |
|---|---|---|
| 機能（照合表 22 行） | 22 行すべてが Plugin＋ゲーム側で作れる。**§4.2 に名前の出る旧の test（約 50 本）は同じ主張のまま全部写して緑**。残り約 580 本は S8 で「写す・捨てる（理由）」の一覧を出し、人が通す | 旧の関数名・状態の型・内部の分け方 |
| 場面の見た目（主な **21 場面**） | `title`・`nvl`・`adv`・`choice`・`eaves`・`studio`・`invite`・`ending`・`still`・`log`・`save`・`load`・`settings`・`ask`・`credits`・`cast-sample` の 16 と、縦の `portrait-nvl`・`portrait-adv`・`portrait-choice`・`portrait-save`・`portrait-settings` の 5。**合格は要素の一覧の字の一致**: 場面ごとに「見える物」（話し手・行の数・ルビの数・選択肢の数と選べるか・立ち絵の鍵・背景の鍵）を probe か `Tape.ScreenObject` で出し、旧の控えと比べる。**画素の差の割合は並べる順を決めるのに使う**（字が主の場面は 1% でも欠けが出る・写真のぼかしは 5% を越えうるので合否に使わない）。差のある場面は並べて人が通す | 35 枚の SHA の一致。`portrait-tooltip`・`portrait-short-*`・`portrait-cast-veil` の画素一致（壊れていない事を目で見る） |
| e2e の流れ | **`.flow` 7 本と `e2e/vocab.json` を旧とバイト一致のまま使う**（直すのは見本の `E2e` の中身だけ）。`expect` の行が旧と同じ。tape の 3 flow（`tape`・`tape_own_pace`・`tape_thanks`）は engine の Tape S2 の後に足すので、**当面 4 本**（`bookmark`・`kept_map`・`showcase`・`true_ending`） | World の要約（指紋）・コマの画素・probe の内部の値 |
| 語彙 | 複数の Plugin の `YarnCommands.Spec` を合わせた `vocab` が、旧と同じ動詞・役になる（`bin/fge yarn` の検査が緑） | — |

**価値の数（「軽いけど価値がある」を測る。人の目安として提案。§6 の決め 4）**
1. 見本 ① で**新しい会話を 1 つ足す時に触るファイルは 2 本以内**（yarn と、要れば Doc 1 つ）。
2. 見本 ② のゲーム側は旧 12,845 行の **60% 以下**（約 7,700 行。見込み 7,000〜8,000 行は線の上なので、S0b の配線の実測と案 X/Y で見込みを直し、越えそうなら S6 の前に人へ戻す）。うち「旧から変えずに写しただけの行」の割合も報告する（写しが 8 割なら Plugin の価値は小さい合図）。
3. 6 つ全部の `Controls`・`View` の繋ぎは **60 行以内**（§1.3）。
4. 1 Plugin あたりのゲームの描くコードは **200 行以内**（§1.6）。
5. S9 の 3 本の書き直しで、元から減る行数が**中央値で 20% 以上**・作れなかった所（自由度の欠け）が 1 本あたり **3 つ以内**。

### 4.2 照合表（22 行＋テープ）

第 1 版 §4.1 の表を引き継ぐ。templates-out §4 の誤り（実在を `templates/sound-novel-starter` の test・e2e・`assets/novel.shots.json`・`reference/SHA256SUMS.txt` で確かめた）:
- 場面の名前は `engawa`・`night`・`morning`・`lane`・`hold*`・`small-*` ではない（今の `reference/` に残る古い PNG の名前。git で追跡されているのは SHA256SUMS など計 4 ファイルと PNG 1 枚だけで、PNG は `make render-all` が作る）。実在の基準は SHA256SUMS の 35 行: 場面 `title nvl adv choice eaves studio invite ending still log save load settings ask credits cast-sample` ＋ `portrait-{adv,ask,cast-sample,cast-veil,choice,credits,eaves,ending,log,menu,nvl,save,saveload,settings,short-nvl,short-save,short-settings,title,tooltip}`。
- 行 13 に TestGate は当たらない（Gate は行 8）。行 11 の「待ち」に TestLoadWait は当たらない（行 21）。待ちは `TestGameHooks` の wait の節と showcase.flow。
- 旧の `@Test` 数: TestRules 77・TestGameHooks 79・TestSpeaker 62・TestAudio 44・TestCast 43・TestPortrait 34・TestTape 34・TestActors 29・TestGate 29・TestStageEffects 24・TestGesture 19・TestScriptEdits 19・TestRail 19・TestCommands 18・TestDocs 18・TestPropertyTween 18・TestMigrate 16・TestFlowVideo 12・TestSmallScreen 9・TestTapeCore 7・TestTrace 7・TestLoadWait 2（計 約 630）。
- 行 2（ルビ）・行 6（字の置き場）は、ゲーム側＋engine の `RichText` が受け持つ。`fits` の test（ルビで行が増える・小画面で頁が送られる）を見本に置く。
- 受け持ちの名前は第 3 版のもの（`conversation`・`screen-fx`・`options-menu`）。

行ごとの受け持ち（test の関数名は旧のもの。TestSpeaker 以下の関数名は S0a で `outline` から写す）:

| # | 機能 | 旧の test（ファイル・関数の例） | flow | 場面 | 受け持ち |
|---|---|---|---|---|---|
| 1 | 台詞・地の文・話し手 | TestRules `testNewGameOpensTheOpeningNodeOnItsFirstLine`・`testAdvanceMovesToTheNextSayAndMarksSeen`・TestTrace・TestSpeaker | true_ending | nvl・adv | conversation |
| 2 | ルビ | TestRules `testReplaceKeepsTheRubyAfterIt`（配置の test は S0 で確定） | — | nvl | ゲーム側（engine の `RichText`） |
| 3 | 選択肢・条件・変数 | TestRules `testChoicesBlockAdvance`・`testConditionalChoiceNeedsBothLetters`・`testCursorSkipsChoicesThatCannotBePicked`・TestCommands | kept_map | choice | conversation |
| 4 | 背景のぼかしと切り替え | TestGameHooks `testTheFirstBgCrossesFromTheInitialBackdrop`・`testSlideOfTallPhotosOnAPortraitScreenLeavesNoGap`・TestRules `testBackdropCrossfadeEndsAtItsSeconds` | showcase | eaves・studio・invite・ending | screen-fx（ぼかしと時間帯の色は見本のシェーダー） |
| 5 | 枠の型（NVL/ADV）・頁・枠を消す | TestRules `testNvlPageKeepsEarlierLinesUntilClear`・`testNvlPageTurnsWhenRowsRunOut`・`testAdvStacksLinesOnThePage`・`testAdvPageTurnsWhenTheBackdropChanges`・TestSpeaker の window の節 | showcase | nvl・adv | conversation（頁の積み方）＋ゲーム側（枠の絵） |
| 6 | 字の置き場・大きさ・揃え・速さ | TestSmallScreen・TestRules `testNoWaitShowsTheWholeLineAtOnce` | showcase | portrait-short-nvl | ゲーム側＋conversation（速さ） |
| 7 | 話し手を明るく・字を出さずに話す | TestSpeaker・TestCast | showcase | cast-sample | portrait-cast |
| 8 | 払い・タップで選ぶ選択肢 | TestGate・TestGesture | showcase | portrait-choice | **ゲーム側**（旧の Gate・Gesture を見本が持つ） |
| 9 | 環境音・音楽・効果音 | TestAudio・TestRules `testScriptSoundEffectsAreHeard`・`testLoadingIsSilent`・`testVolumeSettingsReachTheMixer` | showcase | —（音の記録） | ゲーム側（`options-menu` が音量） |
| 10 | 画面の演出 | TestStageEffects・TestPropertyTween・TestGameHooks `testTweenMovesAGameKeyOverTime` | showcase | eaves・ending | screen-fx |
| 11 | 待ち | TestGameHooks `testATapEndsTheWalk`・`testOneTapStopsAtAPlainWait`・`testTheSwitchStopsAtAWait` | showcase | — | conversation |
| 12 | 立ち絵と小物 | TestActors・TestPortrait・TestCast | showcase | cast-sample・portrait-cast-sample | portrait-cast |
| 13 | 文字送り・オート・スキップ・既読 | TestRules `testAutoAdvancesAfterTheWait`・`testSkipStopsAtUnreadLines`・`testSkipPassesReadLines`・`testSkipEverythingPassesUnreadLines`・`testKeepSkipWaitsAtChoicesThenContinues`・`testPressingStopsAutoAndSkip` | showcase | — | conversation |
| 14 | バックログ・そこへ戻る | TestRules `testLogKeepsNewestFirstAndCapsAtLogMax`・`testPickedChoiceIsLogged`・`testJumpFromLogGoesBackToThatLine`・TestRail | showcase | log | backlog |
| 15 | ロールバック | TestRules `testRollbackReturnsToThePreviousLine`・`testRollbackOverAChoiceUndoesItsVariables`・`testRollbackAtTheFirstLineOnlyNotices`・`testRollbackWorksOnLinesReplayedByALoad` | bookmark | — | backlog |
| 16 | セーブ・ロード・クイック・オート | TestRules `testLoadingRestoresPlaceAndStage`・`testQuickSaveAndQuickLoad`・`testAutosaveAtEachNewNode`・`testSavesSurviveJson`・`testALaterVersionIsRefused`・TestMigrate | bookmark | save・load | save-slots（`save`） |
| 17 | 確認のウィンドウ | TestRules `testSavingOverAFilledSlotAsksFirst`・`testDeletingASlotAsksThenRemovesIt`・`testCloseButtonAsksBeforeQuitting`・`testAskingStopsTheStoryClockAndBlocksAdvance`・`testAnsweringNoKeepsReading` | bookmark | ask | options-menu |
| 18 | 設定 | TestRules `testSlidersStayInRange`・`testHeldPointerDragsTheSlider`・`testResetRestoresDefaults`・`testPairSettingsToggle`・TestDocs | — | settings・portrait-settings | options-menu |
| 19 | タイトル・クレジット | TestRules `testStoryEndRollsTheCredits`・`testContinueLoadsTheNewestSave`・`testContinueWithoutSavesOnlyNotices`・TestDocs | true_ending | title・credits | ゲーム側 |
| 20 | スマホの小さい画面 | TestSmallScreen | — | portrait-short-* | ゲーム側 |
| 21 | ブラウザ版の裏読み・タッチの払い | TestLoadWait・go の `exportweb_touch_test`・web-load-check-2d（的に足すかは §6 の決め 5） | — | — | ゲーム側（`projectFields` の既定値） |
| 22 | 縦の画面 | TestRail | — | portrait-nvl・portrait-adv・portrait-choice・portrait-save | ゲーム側（`Layout`・`Rail`） |
| 付 | テープ | TestTape・TestTapeCore・TestFlowVideo | tape・tape_own_pace・tape_thanks | — | `conversation` の tape の写し関数（行が `Tape.Marker` になる事は TestTapeCore 相当の test を見本 ①②に置いて S2〜S6 で見る）。**`TestTape` 34・`TestFlowVideo` 12・tape の 3 flow は engine の Tape S2（`writeTape`）の後に、見本 ② に写す**（それまで旧の 3 flow と 3 test は §4.4 の控えに置き、§6 決め 6 の「旧を外す」は旧の tape の守りが見本へ移るまで待たない代わりに、templates-out §2.5 の表へ「tape の会話の test・flow は S2 の後」と 1 行足す） |

### 4.3 e2e の扱い

`bookmark`・`kept_map`・`showcase`・`true_ending` を見本 ② へバイト一致で写す（`tape*.flow` 3 本は engine の Tape S2 の後に足す）。`e2e/vocab.json` も同様。旧の記録（`expect` の結果）を §4.4 で控え、新の記録と同じ字かを見る。道具: 既存の `make migrate-baseline`・`migrate-new`・`bin/fge migrate diff`（Makefile の 69〜110 行）。S0a で、指紋・画素を外した突き合わせができるかを確かめる。見本 ① は自分の flow（話しかける・ショップ）を持つ。

### 4.4 旧が別リポへ移った後でも比べられる形（S0a で先に控える）

旧テンプレートを移す前に、次を engine リポの `bench/novel_plugin/baseline/` へ置く:
- `reference-35.sha256`（旧の SHA256SUMS のコピー）と、主な 21 場面の**縮めた PNG**（1/2・約 2〜3 MB と見込み、量は S0a で測って人に見せる）。
- **場面ごとの「見える物」の一覧**（§4.1。話し手・行の数・ルビの数・選択肢の数と選べるか・立ち絵の鍵・背景の鍵）の字。
- flow 4 本（と tape 3 本も撮っておく）の `expect` の結果・`tape.json`・終わりのセーブ。
- `git tag templates/sound-novel-starter-last` と旧の engine の版。旧の絵を取り直す手順（別リポを clone → その tag の engine で `make render SHOT=<場面>`）を baseline の README に 5 行。
- 比べる go のテスト（`go/novelparity`）: 見える物の一覧の差と画素の割合を出す。**差は一覧に出すだけで赤にしない**。
- S9 の 3 本（kankan・haioku・calamity-dragon-bride）の**書き直し前の行数・ファイル数・画面の絵**もここで控える。

## 5. 段（段ごとに担当を替える・各段の終わりに緑の門）

**運用（依頼文に必ず書く 3 つ）**: ① 段（調べる → 確かめる。段ごとに担当を替える）② 引き継ぎメモは `plans/novel-plugin.notes.md`（各段の終わりに担当が数行）③ 親が先に `bin/fge refactor search` で引いた名前（上の engine の部品と、旧の `World`・`WorldRead`・`NovelBeat`・`Commands`・`Saves`）。担当は **sonnet が既定**、opus は S0b の設計と §6 の判断だけ。java・go・make は**同時に 1 人**。絵に触る段は「画素の差が出たら入れる前に止めて報告」・先に差の画素数。報告にログは貼らず末尾の数行。`.flix` は refactor（search・show・outline・context）で読み、grep を使わない（依頼文に表を貼る・報告に refactor の回数と grep を使った所を書かせる）。

（S7 は tape を Plugin にしないので欠番。S9 は人の決めの名前を残した。）

| 段 | 何を | 動く物（緑の門） | 見積 |
|---|---|---|---|
| S0a 控え（旧を移す前に必ず終わらせる） | §4.4 の控え一式・§4.2 の関数名の確定・**S9 の 3 本の確かめ**（GitHub の `ababup1192/kankan`・`haioku`・`calamity-dragon-bride` が存在する事は `gh repo list` で見た。S0a で各リポの場所・private か・使っている engine の版・旧の sound-novel-starter から作ったか（作ったなら版）・src の行数とファイル数・Plugin の線に乗らなそうな所の当たりを控える。版が古ければ版上げは S9 の外に分けて書く）・既存の migrate の道具の動き方 | 控えが置けた・`make migrate-baseline` が通る | 3 h（旧が「見える物の一覧」を出せなければ旧に一覧を書き出す小さいコードを足す 1〜2 h を別に見る） |
| S0b 試し（opus が設計・sonnet が試し） | ① `conversation` の最小（行・選択肢）を row か組で World に繋ぐ・`Clock` の型引数 `c` ② **ノベル側で崩れやすい所を 1 本通す**（`NovelBeat` の待ち 3 種＋ロールバックの当て直し＋`Silent` の当て直し。§1.4 の契約） ③ 入力の取り合い（`Consumed`）④ **案 X と案 Y を 30 分ずつ**（§1.6）⑤ `PropertyTween` が `EcsTween` で置き換わるか・`screen-fx` が 150 行以上になるか ⑥ 配線の行数の実測 ⑦ 6 つの API 案を 1 ファイルに | 試しの check・test が緑・§1.4 の契約（Json の持ち方を含む）が通った・案 X/Y・保険案 A・`screen-fx` の要否が決まった・価値の数 2 の見込みを直した（線を越えそうなら S6 の前に人へ戻す）。**人へ戻す** | 6 h |
| S1 道具 | T1（種・`projectFields`・2 回流して不変）・T2（案内・見た目の語の検査） | `bin/fge plugin check`・go テスト・`plugin add` の 2 回流し | 3 h |
| S2 conversation ＋ 見本 ① | `conversation`（データを返す形）と、見本の描くコード（窓・字・選択肢）・最小の flow | Plugin の test・見本の check・test・flow が緑・ノベルの語彙が Plugin に無い（字の検査） | 11 h（`conversation` の tape の写し 1 h を含む） |
| S3 backlog ＋ portrait-cast | 2 つを書き、見本 ① に足す | Plugin の test・見本 ① の flow 2 本（会話・ショップ）が緑 | 8 h |
| S4 options-menu ＋ save-slots | 設定・`Ask`・セーブ枠を書き、見本 ① に描くコードを足す（`save` に requires） | Plugin の test・設定・セーブの flow・描き出し 3 枚を人が見る | 8 h |
| S5 screen-fx | S0b で要と決まった場合だけ。見本 ① に 1 画面の切り替え | Plugin の test・見本 ① の check | 4 h |
| S6 見本 ② ノベルを組む | `bench/novel_plugin`: S2〜S5 の Plugin ＋旧から写すゲーム側。`WorldRead` などの規則を新しい口の上で書き直す。**見積は S0b の後に実測で直す前提**（今の幅は大きい） | check・test・e2e 4 本・主な 21 場面が描ける | 14〜18 h |
| S8 比べ | §4.1 の全部（要素の一覧の字・写した test 約 50 本・残りの一覧・価値の数 1〜4）。**差のある場面を並べて人が通す** | §4.1 の「求める」が全部緑（または人が通した） | 5 h |
| S9 評価（Plugin の形が固まった後） | 3 本（kankan・haioku・calamity-dragon-bride）を Plugin で書き直し、**減る行数・使い勝手（配線の行数・check の赤の往復・詰まった所）・自由度（作れなかった所の一覧）**を表にする（§6.5）。**範囲: 1 本は全部、2 本は主な画面と演出の 2〜3 か所**。**private リポは元の main を触らず、枝（か一時の写し）で書き直して push しない**。engine リポへ置くのは結果の表だけ（コードと絵は持ち込まない）。java・make を回す担当は**同時に 1 人なので 3 本は順に**走らせる | 3 本が動く（範囲のとおり）・表ができた。**価値の数 5**（20% 減・作れなかった所 3 つ以内は S0a で元の行数が分かってから人と合わせる）。人へ戻す | 約 15 h（根拠: 全部の 1 本は S6 の実測の 1/2 ≈ 7〜9 h・2 本は各 3〜4 h。S6 の実測で直す。幅 12〜22 h） |
| 旧を外す | templates-out 段 8 に合流（別リポへ・移し先の確定） | templates-out 段 6b と同じ release の門 | 5〜6 h（templates-out 側） |

計 **約 82 h**: S0a 3・S0b 6・S1 3・S2 11・S3 8・S4 8・S5 4・S6 14〜18・S8 5 ＝ 約 62〜66 h、S9 約 15 h、レビュー約 4 h（幅 72〜98。S5 が要らなければ −4 h）。うち見本の描くコードは S2〜S4 で約 8 h・S6 の写しで約 5 h を含む。推測で実績は無い。S0b の実時間から S2 以降を見積り直して人へ戻す。

## 6. 人に決めてほしい事（おすすめを先に）

| # | 決め | おすすめ | 理由・代替 |
|---|---|---|---|
| 1 | Plugin の数と線 | **6 つ**（conversation・backlog・portrait-cast・screen-fx・options-menu・save-slots。tape は conversation の小さい関数・払い・寸法・タイトルはゲーム側。`screen-fx` は S0b で 150 行未満なら外す） | engine の部品の上に足すだけの物に絞った。代替: 4 つ（backlog を conversation、save-slots を options-menu に入れる・配線が減るが他ジャンルで要らない物が付く）・8 つ以上（Gate・text を昇格） |
| 2 | 見本の置き場 | **どちらも bench**。② の assets 約 6.5 MB を engine リポへ | bench の門の足し方がある。代替: ② の写真を縮めた版で門を回す（重さと画素差の扱いを分ける）・assets を別リポから取る |
| 3 | `plugin add` の道具の拡張（T1・T2） | **GO**（fge の道具） | 無いと Doc と `project.json` の欄を手で足す事になる |
| 4 | 「同等」の線と価値の数（§4.1） | **要素の一覧の字の一致・写す test 約 50 本・flow は 4 本バイト一致・価値の数 5 つ（会話の追加で 2 ファイル以内・旧の 60% 以下・配線 60 行以内・描くコード 200 行以内・S9 で 20% 減）** | 数は人の目で調整。代替: 数を決めず S9 の結果を見て決める |
| 5 | web の的に見本 ② を足すか | **手で 1 回だけ流し、release の門には入れない** | web-load-check-2d の時間が増える |
| 6 | 旧テンプレートを外す時期 | **S8 が緑（または人が差を通した）の後・tag を打ってから。旧の tape の test・flow は §4.4 に控え、Tape S2 の後に見本 ② へ写す** | 旧の基準は §4.4 の控えに残る |
| 7 | Gate・Layout を昇格するか | **今は昇格しない** | 他の使い手が無い |
| 8 | S0b の後に人へ戻す | **戻す**（案 X/Y・`screen-fx` の要否・見積の直し） | 幅が広い |
| 9 | 見た目を入れない線と矩形の渡し方（§1.6） | **GO**（Plugin は論理データ・矩形はゲームが `UiFocusNav.Target` で渡す・手本は見本 ① から生成） | ゲーム側が毎回書く描くコードは約 480〜800 行（案 Y なら減る） |
| 10 | tape の持たせ方 | **案 a: Plugin は作らず `conversation` が `Tape.Marker` へ写す小さい関数（約 50 行）を持つ**。tape の test・flow は Tape S2 の後に見本 ② へ | 人の 12-06 の決め（セリフの注釈はどのゲームでも）に合う。**案 b（代替）**: 別計画のまま、旧を外す時期をその計画が緑になるまで待つ（または控えて templates-out §2.5 に 1 行）。 |

## 6.5 人の決め（12-08）

- §6 の 10 件はおすすめどおり（決め 2 は下の「見本の素材」で差し替え）。
- Plugin の説明は 3 か所だけ: `plugin.json` の `summary`・`usage`、src の頭の使う側の例、描く手本（見本ゲームの描くコードを写して直す形）。Plugin ごとの長い README は作らない（読むのは主にエージェントで、長い文書はトークンを食いコードとずれるため）。
- **見本の素材（決め 2 の差し替え）**: engine に入れる見本（dialogue_sample・novel_plugin）は画像の assets を持たない。立ち絵・背景は黒いシルエットをシェーダーで描く（宣言シェーダーか式の ShaderDoc）。音は最小限（合成か数個の短い効果音）で、assets はなるべく 0 に近づける。旧テンプレートとの「同等」は要素の一覧の字と流れで見て、絵の差は比べない（写真の 6.5 MB は engine リポへ入れない）。
- **評価の段（S9・Plugin の形が固まった後）**: リポジトリにある既存のノベル 2〜3 本（人の決め 12-08: ababup1192/kankan（縦型ホラー）・haioku（廃屋配信・縦型ホラー）・calamity-dragon-bride（画風を 3 つ選べる縦型）の 3 本。curse_chat は外す）を Plugin で書き直し、① 元のコードから何行減るか ② 使い勝手（配線の行数・check の赤の往復・詰まった所）③ 自由度（元の見た目・演出が Plugin の線で崩れずに作れるか、作れなかった所の一覧）を表にして人に見せる。

## 7. やらない事

- engine の pub を足す事（足すなら §2 の保険案 A と `EcsTween` の `Clock.Time` 版を個別に相談）。Plugin 間の Cmd・Plugin の仕組みの本体の作り直し（別計画）。
- 旧テンプレートの完全再現・35 枚の画素一致・旧の状態の型の保存。
- 音・ルビ・字の配置・タイトル・クレジット・tape の Plugin（tape は `conversation` の小さい関数）。
- Plugin が矩形や絵を持つこと。Plugin ごとの長い README。独自の比喩の名前。

## 8. 確かめられていない事（S0 で潰す）

- row 型か組で Plugin が World に繋がる事・`Resources.With` を row で受ける事・`Clock.Time[c]` の型引数を持ったまま繋がる事。
- **当て直しの契約（`Live/Silent`・`snapshot/restore`・`restoreTo`）が 3 つの Plugin をまたいで通る事**。
- 各 `interact` の `Consumed` で取り合いが旧と同じ順になる事。
- `screen-fx` が 150 行以上になるか・`PropertyTween` が `EcsTween` で置き換わるか。
- 案 X と案 Y のどちらで描くコードが減るか。
- 3 本（kankan・haioku・calamity-dragon-bride）の場所と元の行数（S0a）。
- 行数の見込みは wc の按分で、Plugin 化で増減する。見本 ② のゲーム側 約 7,000〜8,000 行は特に大まか。
- `ITEMS.tsv` と SHA256SUMS の食い違い。基準は SHA256SUMS を正とする。
