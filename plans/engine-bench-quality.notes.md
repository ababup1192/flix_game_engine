# engine-bench 見た目と出来の比べ（引き継ぎメモ）

## 見た目

作ったエンジンを伏せて画面写真だけで採点（写真: scratchpad/anon/G1〜G6・各 G 最大 8 枚・G6 は 12 場面 1 枚）。
項目: 主役の分離 4・形が物として読める 5・面の階調/質感 4・層 3・まとまりと色 4（計 20）。

| G | ジャンル | 主役 | 形 | 階調 | 層 | まとまり | 合計 |
|---|---|---|---|---|---|---|---|
| G1 | プラットフォーマー | 3 | 3 | 3 | 3 | 4 | 16 |
| G3 | プラットフォーマー | 2 | 3 | 3 | 3 | 3 | 14 |
| G4 | プラットフォーマー | 4 | 5 | 4 | 3 | 3 | 19 |
| G2 | RPG | 4 | 4 | 4 | 3 | 4 | 19 |
| G5 | RPG | 3 | 3 | 3 | 2 | 3 | 14 |
| G6 | RPG | 3 | 4 | 2 | 3 | 3 | 15 |

順位: プラットフォーマー G4 > G1 > G3 ／ RPG G2 > G6 > G5。

### 理由（項目ごと 1 行）

- G1: 主役=小さいが青緑で背景から浮く / 形=フードの子・紫の丸い敵・赤い鳥・トゲ、どれも小さく見分けは付くがぎりぎり / 階調=山に陰影・市松の丘、地面の土は平たい / 層=空・雲・雪山・丘・地面の 4 段で、昼と夕の 2 色調 / まとまり=色調が場面ごとに揃い一番落ち着く。
  - 何も聞かされない人の目: 主役「フードをかぶった小さな猫か子ども」、敵「紫のスライムかキノコ」「赤い鳥」。
- G3: 主役=1 面で主役が土の中に描かれて見える（地面の手前と奥が逆か、埋まっている）/ 形=赤帽の主役ははっきり、敵は赤い小鳥くらいで少ない / 階調=山・レンガ・紫の廃墟に陰影あり / 層=空・雲・山・柱・地面 / まとまり=面名の帯が遊んでいる最中も画面中央を覆い、主役を隠す。
  - 主役「赤い帽子の配管工ふうの子」、敵「赤い鳥（コウモリ？）」。
- G4: 主役=縁取りがあり大きめで一番読める / 形=緑帽の子・赤いキノコの敵・紫のコウモリ・石ブロック・木、全部すぐ物と分かる / 階調=空のディザ・小石入りの土・石の面取り / 層=空・雲・雪山・丘と木・地面 / まとまり=落とし穴が濃い緑の四角で塗られ穴に見えない・暗紺の帯が画面幅いっぱいで重い。
  - 主役「緑の帽子の冒険少年」、敵「赤いキノコ」「紫のコウモリ」。
- G2: 主役=茶髪の勇者が道の上ではっきり / 形=看板つきの家・井戸・柵・ゴブリン・王冠のオーガ、物として読める（野のコウモリだけ平たい）/ 階調=草に模様・石壁・戦闘の背景に石の質感 / 層=地図・人・窓の 3 段がはっきり / まとまり=ドラクエ型で色数を抑え一番整う。
  - 主役「旅の少年」、敵「棍棒のゴブリン」「王冠の赤い鬼」「紫のコウモリ（蛾にも見える）」。
- G5: 主役=小さい青い子で、洞窟の黄色い雑音に紛れる / 形=スライムは読める・ボスは赤い炎のかたまりで何か分からない / 階調=洞窟の壁は質感があるがうるさい・草原は平ら / 層=戦闘の背景が同じ山を等間隔に並べただけで奥行きが無い / まとまり=タイトルは良いが、洞窟の黄色が強すぎる。
  - 主役「青い服の小さな人」、敵「青いスライム」「赤い炎か鳥」。
- G6: 主役=街・野原では小さい青い子が草に溶けやすい / 形=スライム・赤目のコウモリ・大きい緑の悪魔（ボス）はよく読める / 階調=草・空・水がほぼ平塗り / 層=戦闘は空と地面・窓で分かれる / まとまり=原色が強く、絵本調で揃ってはいる。
  - 主役「青い帽子の子」、敵「スライム」「コウモリ」「緑の悪魔（ガーゴイル）」。

### 一番の差
- プラットフォーマー: G4 は主役と敵が縁取りと大きさで一目で読め、地面にも質感がある。G3 は主役が土に埋まって見える描画の取り違えと、遊び中も残る帯で主役を隠すのが響いた。
- RPG: G2 は家・井戸・敵の形が細かく、草や石に質感があってまとまる。G5・G6 は面が平塗りか雑音で、G5 は戦闘背景とボスの形が弱い。

## 要素

DONE.md が指す所を開いて判定（読むだけ・実行はしていない）。6 本とも SPEC の表の全行が実装にある。差は「確かめ方」と細部。

| ゲーム | 入る | 一部 | 無い | 一部の行・気づき |
|---|---|---|---|---|
| flix RPG | 9 | 1 | 0 | 一部=クリア 10〜15 分（見積もりだけ・3 本とも同じ）。event: gard を (10,9) に置き 14 歩右・2 歩下・emote 1.0 秒・4 ページ・1 歩右へ（rpg.json の台本）。台本が動く間 Play.step は walk を通らない。全滅 wipeGoldRate 0.5 を floor。セーブ saves/bench_rpg.json（map・x・y・dir・hero・flags）。はい/いいえは長老・宿・装備 |
| godot RPG | 9 | 1 | 0 | 一部=同上。event: レオン (3,8) から 13 歩→「！」0.9 秒→4 ページ→2 歩右、busy で止める。全滅 gold/2・宿の前 (16,5)。セーブ user://save.json、2 プロセスで往復テスト。字は OS のヒラギノへ落ちる（素材の決まりは灰色） |
| unity RPG | 9 | 1 | 0 | 一部=同上。event: RIO (11,7)→x=24→「！」60 フレーム→4 ページ→1 歩、Script() の busy で止める。全滅 gold/=2・村 (10,5)。セーブ persistentDataPath/save1.json、2 プロセスで往復テスト。字を作らず文章は英語 |
| flix PF | 10 | 0 | 0 | coyote 0.1・buffer 0.1・cutJump 0.45・accel 420・drop 0.2 秒（game.json）。動きは engine の Plugin.PlatformerBody を写して使う。カメラ先読み 40px・縦 deadzone 24px。視差 0/0.25/0.5 の 3 層。無敵 1.0 秒 |
| godot PF | 10 | 0 | 0 | COYOTE 0.1・BUFFER 0.1・JUMP_CUT 0.45・ACCEL 420/DECEL 260・DROP 0.25。先読み 40px・縦は着地時だけ追う±72px の帯。Parallax2D 3 層（0.1 自動流れ/0.25/0.5）。INVULN 1.0 |
| unity PF | 10 | 0 | 0 | COYOTE 0.1・BUFFER 0.1・離すと上昇を 120px/s に切る・ACC 520/FRICTION 360・drop 0.22。先読み 44px・縦は着地で focusY、空中は 72px の帯。視差 4 層。invT 1.0 |

数え方: RPG 10 行（流れ・時間・地図・歩き・会話・戦闘・買い物・セーブ・イベント・音）、PF 10 行（画面と多重スクロール・流れ・ステージ・敵・一撃死・すり抜け床・動き 5 種・被弾・表示・音）。

## コード

物差し: ①分け方 ②読みやすさ ③データとコードの分け方 ④テスト ⑤直しやすさ（敵・店の品を足す手数） ⑥重複・死んだコード。各 1〜5。

| ゲーム | ① | ② | ③ | ④ | ⑤ | ⑥ | 計 | 本体 | テスト | データ | 絵・音の生成 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| flix RPG | 5 | 4 | 5 | 4 | 5 | 4 | 27 | 2608（38 ファイル・最大 Play 234。dev/doc の雛形由来 約 700） | 156 + flow 12 本 176 | rpg.json 423・maps.json 387（sprite.json 2698 は生成物） | gen_sprites.py 681・gen_maps.py 240・snd.star 138 |
| flix PF | 5 | 4 | 4 | 5 | 4 | 5 | 27 | 1964（24 ファイル・最大 World 398。Plugin 171 は engine から写し） | 537（61 本）+ flow 33 | game.json 42・stages.json 50・shader 144 | gen_sprites.py 811・gen_stages.py 111・snd.star 128 |
| godot RPG | 2 | 3 | 3 | 4 | 3 | 4 | 19 | 1513（game.gd 1328 に全部）+ data.gd 込み | run_tests 382・save_roundtrip 37・balance_sim.py 67 | data.gd 134（定数） | art.gd 375・sound.gd 306 |
| godot PF | 4 | 4 | 3 | 4 | 4 | 4 | 23 | 1811（14 ファイル・最大 stage 283） | tests.gd 427（55 項目・ボット） | levels.gd 159（文字列） | gfx.gd 492・audio.gd 204 |
| unity RPG | 2 | 3 | 2 | 3 | 2 | 4 | 16 | 1476（Game.cs 1014 に全部）+ Editor 38 | AutoTest.cs 351（82+8 件・ビルドした本体で） | Data.cs 83・Maps.cs 170（コード） | Art.cs 377・Font.cs 74・Sfx.cs 215 |
| unity PF | 2 | 3 | 3 | 4 | 3 | 4 | 19 | 812（Game.cs 721 に物理・敵・カメラ・描画）+ Editor 53 | AutoTest.cs 370（64 件・ビルドした本体で） | Level.cs 91（呼び出しで組む） | Art.cs 528・Font5.cs 101・Sfx.cs 175 |

点の理由（短く）:
- flix RPG: 会話・店・宿・イベントを rpg.json の台本（say/ask/walk/emote…）で書き、コードは台本を回すだけ。敵・品は JSON と絵の追加で足りる。Session に setNow=withNow・text=say・continueWith=replaceRun の同じ本体の別名 3 組。テストの期待値が 24+7 のような手書き。
- flix PF: 調整値はほぼ game.json。Foe.shoot の 64.0・弾の life 4.0・踏みの 6.0・跳ね 1.4 倍だけコードに残る。テストは純粋関数で境目（コヨーテ内/外・先行入力）まで。新しい敵の種類は FoeKind・Foe.step・sizeOf・文字の 4 か所。
- godot RPG: await のコルーチンで台本のように読めるが、町・会話・店・戦闘・セーブ・描画が 1 ファイル。台詞と道具の効果（名前で match）はコード。テストは実ゲームを 1 本の筋で動かす（順に依存）。
- godot PF: 敵ごとに 1 スクリプトで Node の分け方が自然。調整値は各スクリプトの const（重力 900 が player と walker に重複）。
- unity RPG: 1 つの MonoBehaviour にゲーム全部。道具の効果は Items[0]/[1]/[2] の添字で分岐、成長は SaveData の式。テストはビルドが要る自動プレイだけ。
- unity PF: 定数は頭に集まるが、物理・敵 3 種・カメラ・HUD・描画が Game.cs。敵の当たり（Top/Bot）を種類で分岐。

まとめ: RPG flix > godot > unity、PF flix > godot > unity。差の大半は雛形（flix は World/View/Controls/Doc の型と純粋関数のテストが最初からある・PF は engine の PlatformerBody を使える）。Godot/Unity は担当が 1 セッションで書いたため「1 ファイルに全部」へ寄り、Unity はシーンを使わずコードで全部組むのでテストもビルド経由。flix の絵は Python が sprite.json を書く形で、SPEC の「エンジンの道具だけ」の読み方では灰色。

## 9 回目 p1（flix PF・雛形に仕事の配り方）

spike/p1 コミット bfafbf5（読むだけ・実行なし）。DONE.md の表 10 行を開いて判定。

| ゲーム | 入る | 一部 | 無い | 一部の行・気づき |
|---|---|---|---|---|
| flix PF 9 回目 p1 | 10 | 0 | 0 | coyote 0.1・buffer 0.1・cutJump 0.4（離すと上向き速さを 0.4 倍）・accel 480・drop 0.2 秒（game.json）。動きは `bin/fge plugin add` の Plugin.PlatformerBody（写し）。カメラ先読み 44px（lookRate 2.5）・縦 deadzone 28px（着地中は 2px）。視差 空 0.1・遠景 0.2・中景 0.5・タイル 1 の 4 層（倍率は View に直書き）。無敵 1.0 秒・ノックバック 0.3 秒操作不能。残機 3・ライフ 3。効果音 8 種・曲 2 本。表の確かめ先は DONE.md が行ごとに test 名か flow 名で指す |

調整値の直書き（コードに残る物）: Stage の当たり箱の大きさ（歩く 14×12・撃つ 14×15・飛ぶ 14×12・弾 6×6・旗 16×32・祠 20×40・トゲ 12×7）・踏みの高さ 10.0・踏んだ後の跳ね 1.3 倍・撃つ敵の縦の射程 96.0・穴の余白 24.0・カメラ縦の 0.55/0.05・着地中の deadzone 2.0・歩く敵の前 7.0。View の視差 0.02/0.1/0.2/0.5 と空の色分け。World の endingLockSeconds 1.0（WhyNot つきの関数）。

| ゲーム | ① | ② | ③ | ④ | ⑤ | ⑥ | 計 | 本体 | テスト | データ | 絵・音の生成 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| flix PF 9 回目 p1 | 5 | 4 | 4 | 4 | 3 | 4 | 24 | 1625（src 25 ファイル・最大 View 331・Stage 318）。担当が書いた核は 1120（Stage・World・Level・View・Sound・Res・Controls・ZOrder・Design・Main・Game）。Plugin 184 は plugin add 由来。doc/ 352・dev/ 151 は雛形を直した物 | 163（Stage 16 本・Sound 5 本・Docs 1 本）+ flow 11 本 84 行（+vocab 39）。plugin 由来 test 170（25 本）は別 | game.json 50・stages.json 45・theme 21・keys 22・scenes 54（schema 約 1100 は生成） | px.star 711・gen_stages.py 75・merge_sprites.py 20・snd.star 58（pxsrc.json 2316・out/*.sprite.json は生成物） |

点の理由:
- ①5: 規則（Stage）・地図の読み替え（Level）・画面の流れ（World）・描画（View）・音（Sound）・Doc が分かれ、Stage と World は純粋。ただし Stage が敵・当たり・カメラまで持ち 318。
- ②4: WhyNot つきで読める。stepRunning 約 50 行・fight/hurt が `{ body, vitals, cues }` を何度も組み直す。
- ③4: 調整値は game.json 36 項目・地図は JSON。当たり箱の大きさ・踏みの閾値・視差の倍率は直書き。
- ④4: Stage の規則（踏む・被弾・無敵・コイン・中間地点・残機・穴・すり抜け）は Doc 由来の期待値（maxHp・stompBounce・missSeconds）と位置は手書き。境目（コヨーテ内/外・先行入力あり/なし）は plugin 側のテストで見る。敵 3 種の動き（折り返し・上下・弾）・トゲ・弾の被弾に単体テストが無く flow/絵頼み。1 回目の 61 本に比べ薄い。
- ⑤3: 敵を 1 種足すと Level.Kind・kindOf・spawnEnemy・enemyBox・stepEnemy・View の描き分け・GameDoc の欄・sprite・Stage.fight 以外の当たり…と 7〜8 か所。
- ⑥4: 死んだ物は見当たらない。`if (stage == 2) c#bg else c#bg` のような同じ枝・afterSeed の record 組み直しの重複・pxsrc と px.star の二重の絵の元が少し。

1 回目の flix PF（27）との比べ: 良くなった点 = 調整値が Doc に 36 項目あり、DONE.md が SPEC 行ごとに確かめ先を test/flow 名で指す・flow が 11 本で動きの手触り（慣性・可変ジャンプ・カメラ）を e2e で見る・Plugin を `plugin add` で使い engine の物と差が出ない。悪くなった点 = 敵の追加の手数が増え（3→7〜8 か所）・敵の動きと弾に単体テストが無く・当たり箱と視差の倍率が直書き（1 回目は game.json・shader へ寄せていた）・本体最大が View 331 に対し 1 回目は World 398 と同程度だが Stage に敵とカメラが同居。

## お題 C（TD）3 本

読むだけ（実行なし・refactor 未使用・.flix に grep は「塔の種類名が出るファイル数」を数えるのに 1 回だけ使用）。SPEC「自動で確かめる物」1〜10 を 1 本ずつ期待値つきで確認。

| エンジン | 必須 1〜10 | テスト総数 | 点（①〜⑥・計） | 自作コード行 | 最大ファイル | 塔を足す箇所 |
|---|---|---|---|---|---|---|
| Godot | 10 ○ | 15 本（10 + 地図・HP・波末のお金・升の選び・画面の流れ）＋ sim_bot | 3 4 3 4 3 4 = 21 | 2399（8 ファイル）＋テスト 428 | stage.gd 1147 | 5 ファイル（data・rules・tower・stage・main） |
| Unity | 10 ○ | 14 本（10 + HP 式・職人/軍資金・波末報酬）＋ BalanceBot 1 | 4 3 2 4 3 4 = 20 | 2385（9 ファイル）＋Editor 75＋テスト 302 | GameMain.cs 1122 | 3 ファイル（Data の並列配列・Sim・GameMain 6 か所） |
| flix | 10 ○ | 22 本（10 + 流れ・ゲームオーバー・漏れ・全波クリア・HP 式・升の選び・Doc・通しプレイ） | 5 4 4 4 3 4 = 24 | 1998（15 ファイル・dev/doc は除く）＋テスト 246 | Battle.flix 484 | 5 ファイル（Stats 13 か所・Models・Battle・SceneView・Controls） |

- 必須テスト: 3 本とも「弱」は無し。Godot は Stage ノードを実際に立てて傷・分裂・置く・売るを通す。Unity は純 C# の Sim を直接叩き、2 は逆順（50% の後に 40%）も見る。flix は純関数（hurt・slowBy・settle・place）の戻り値を組で比べ、4 は 4 体目に跳ばないことまで見る。
- Sim と View: Unity は Core（Sim・Data・Stages）と View に分かれ、Sim は Unity 型を Vector だけに絞って EditMode で動く。flix は Battle（純）と World/View/SceneView が分かれる。Godot は stage.gd 1 本にルール・3D 構築・入力・UI が同居（rules.gd・data.gd だけが純）。
- 数値表: 塔・敵・波は Godot が data.gd の const 辞書、Unity が Data.cs の配列（enum 添字の並列配列で足す時にずれやすい）、flix は地図と波が stages.json、塔・敵の表は Stats.flix にコード（WhyNot コメントで意図的と明記）。倍率とカード効果は 3 本ともコード。
- 差の要点: flix が頭一つ（型で分けた純関数とテストの粒度）。Unity は Core/View の分離は良いが IMGUI の GameMain が肥大。Godot は読みやすいが stage.gd にルールと見た目が混ざり、Node を立てないとテストできない。
- 塔を足す箇所数は 3 本とも大差なし（3〜5 ファイル）。flix は enum 追加で match の網羅漏れをコンパイラが止める分だけ安全。

## お題 C 表現力

読むだけ（実行なし・refactor 未使用）。.flix への grep は 1 回（Battle/World/Controls の debris・flash・yaw・zoom・spark の行番号を引くため。refactor は java を回すので使わない）。動画は 3 本から 20・45・65 秒の静止画を 1 枚ずつ（480 幅）。画素比較はしていない。
場所: G = godot/td/scripts、U = unity/td/Assets/Scripts/View/GameMain.cs（と Synth.cs・Shapes.cs）、F = flix/td/src。

### 段 1: SPEC の見た目・音（○ 入っている / 簡易 / × 無い）

| SPEC の行 | Godot | Unity | flix |
|---|---|---|---|
| 640×360 内部・窓 2 倍・最近傍 | ○ project.godot（stretch=viewport・integer・filter 0） | ○ U:90 RenderTexture 640×360 Point・OnGUI:873 で 2 倍 | ○ SceneView.flix:37 Resolution.Design（engine 任せ） |
| 透視 35°・見下ろし 55° | ○ stage.gd:791,806 | ○ U:95,316（初期の向きは 45° 斜め） | ○ bench_td.look.json fovDeg/pitchDeg・BoardCam.flix:13 |
| 低ポリ・面ごと 1 色・テクスチャなし | ○ geo.gd（SurfaceTool・面ごと法線） | ○ Shapes.cs（面ごとに頂点を分ける） | ○ Shapes.flix（多角形に 1 色・winding をそろえる facing） |
| 9 色だけ | ○ Data.COL_* | ○ Palette.cs（Resources/Mats は Editor の準備で作る） | ○ look.json の 9 色（Doc で直すとその場で変わる） |
| 平行光 1＋環境光＋影 1 枚 | ○ stage.gd:718-737（後処理を全部 off と明示） | ○ U:110-120（Hard 影・強さ 0.55・環境 Flat） | ○ SceneView.flix:20-26 + look.json（強さ 0.75・2048・環境色） |
| ヒット 0.1 秒の白点滅 | ○ enemy.gd:131-141（全部品のマテリアルを白へ差し替え） | ○ U:496,540-545（Hit イベントで flash=0.1） | ○ Battle.flix:110 flash=0.1 + Models.flix:enemyOf(white)（白い形を先に作って差し替え） |
| 倒すと箱 4〜8 個・0.5 秒 | ○ stage.gd:614-620・663-670（3 軸回転・縮む） | ○ U:712-724・783-788（ボスは大きい箱・縮む） | ○ Battle.flix:369-376（4+id%5）・SceneView.flix:55-60（縮む・回転は Y のみ） |
| Q/E 90°・0.25 秒なめらか | ○ stage.gd:807-813（Tween・sine） | ○ U:307-327（SmoothStep） | ○ World.flix:204-211（smooth・turnSeconds は Doc） |
| ホイール 2 段 | ○ stage.gd:815-823（0.25 秒の Tween で寄る） | 簡易 U:315,334（瞬時に切替・イージング無し） | ○ World.flix:210（指数でなめらか・距離は Doc） |
| 効果音 6 種 | ○ 9 種（click・win・lose も）sfx.gd:19-27 | ○ 10 種（Boom・Zap・Click・Deny）Synth.cs:53-124 | ○ 8 種（Click・Refuse）art/sound.snd.star:44-51 |
| BGM | ○ 1 曲 8 小節（三角波＋矩形＋旋律）sfx.gd:96-151・全画面で同じ | ○ 1 曲 16 小節・モチーフ 4 つ Synth.cs:132- | ○ 2 曲（battle 132bpm 8 小節・calm 92bpm 4 小節）画面で切替・ドラム付き Sound.flix:bgmOf |

総じて必須行は 3 本とも落ちなし。差は Unity のズームだけ（簡易）。

### 段 2: SPEC 以上の表現

- 敵の形: flix が最も作り込み（足・目・翼・腕・角など 5 種で各 5〜9 部品。Models.flix:98-139）。Godot は 3〜6 部品（enemy.gd:150-196）で、ボスだけ 6 角柱＋3 本の角。Unity は 2〜7 部品（U:588-632）で最も素朴。
- 塔の形: Godot が最も細かい（頭が別ノードで回る・枝ごとに部品が増える・強化段の印の箱）tower.gd:55-113。flix は段ごと・枝ごとに 5 通りのメッシュを先に作り、段が上がると塔身が 0.12 ずつ伸びる（Models.flix:79-141）が、塔全体が向く（頭だけ回らない）。Unity は頭が別で回る（slerp で追う）U:559。
- 敵の歩き: Godot は飛ぶ敵だけ上下に揺れる（enemy.gd:126）で歩く敵は揺れない。Unity は走る敵だけ跳ね（U:538）・向きを slerp でなめらかに変える・飛ぶ敵は揺れる。flix は全部の敵が歩幅に合わせて跳ね（SceneView.flix:46・walked 由来）飛ぶ敵は sin で上下。ただし向きは瞬時に変わる（Battle.flix:215 の heading を直接）。
- 弾: 3 本とも小さな箱・角錐で軌跡なし。Unity だけ大砲の弾が放物線（U:572）。着弾は 3 本とも射程の輪が広がる（大砲・冷気）。冷気や遅くなった敵の色変え・凍結の見た目は 3 本とも無し。
- 雷: Godot は 3 区間の箱をずらして並べ 0.12 秒（stage.gd:622-641・毎回乱数）。Unity は LineRenderer の折れ線で 0.15 秒・乱数の揺れ（U:726-754）。flix は小さな箱の点を並べ sin で揺らし 0.25 秒（SceneView.flix:81-92・点線に見える）。
- 塔を置く手触り: 3 本とも射程の円・置けない升の赤・赤い通知。差は音: Unity だけ置けない時と押せないボタンで Deny 音（U:463-468,857）、flix は Refuse 音（Sound.flix の refused 差分）。Godot は文字だけで音無し。Godot は道の印（stage.gd:747 の _path_root）と湧き口・ゴールの門、flix も門を作る。Unity は塔を撃つ時に頭が 1.15 倍にふくらむ反動（U:491,559）が唯一の「手触り」。置く瞬間の演出（ぽんと出る）は 3 本とも無し。
- HP: Godot は 3D の板 2 枚（常に正面）・傷つくまで隠す。Unity は IMGUI の 2px 棒を敵の画面位置へ重ねる（U:988-998）ので 3D の絵と別層。flix は 3D の箱 2 つをカメラの向きに合わせて置く（SceneView.flix:51-63）。
- 画面の切り替わり: 3 本とも切替の演出（フェード・スライド）は無し。タイトルの背景は Godot が盤＋塔 4 種＋敵 3 体を置いて回す（main.gd:138-187）、Unity が盤を回す（U:280）、flix が盤だけ回す（View.flix:sceneInOf・塔と敵は無し）。flix はタイトルの「押してね」が点滅する（View.flix:titleOf）。
- UI: Godot は Theme で Button の通常・hover・pressed・無効を作る（geo.gd:128-166・UI の部品任せ）。Unity は IMGUI に自前テクスチャで hover・on・off（U:795-860）。flix は枠＋字を RawDraw で毎回組み、hover の色が無く押下は lit（枠色）だけ（View.flix:button）。1 画面のボタンの座標は 3 本とも手書き。
- 絵の見え方（動画 3 枚）: Unity は盤が大きく画面を占め、升の隙間と影がはっきり見えて最も立体的。Godot は盤が上寄りで右にパネル、升の隙間の線が見える。flix は盤が小さめで下にボタン列、升の継ぎ目と影が薄く平らに見える（面が連続して 1 枚の地面）。

### 段 3: 同じ表現を書くのにかかった行数

| 表現 | Godot | Unity | flix |
|---|---|---|---|
| 敵の破片（生成・物理・見た目・消える） | 約 15（stage.gd:614-620,663-670） | 約 19（U:712-724,783-788） | 約 19（Battle 369-376・163-164・SceneView 55-60・Models 3） |
| カメラの回転と寄り引き（時間のなめらかさ） | 約 16（Tween で 2 つ・stage.gd:807-823） | 約 21（手で SmoothStep・U:307-327） | 約 23（stepCam 8＋turn/zoom 3＋cameraOf 8＋smooth 1・Doc で秒と距離を調整可） |
| 雷の連鎖の見せ方（見た目だけ） | 20（_bolt_fx） | 29（Bolt） | 約 12（sparkInstances の Bolt 枝）。連鎖の選び方は別に Godot 28・flix 約 27 |
| 効果音と BGM | 151（sfx.gd・波形を手で合成） | 193（Synth.cs・同） | 58（snd.star）＋ 68（Sound.flix は名前と鳴らす差分のみ・波形のコード無し） |
| 形の部品（箱・角柱・輪） | 171（geo.gd・テーマ 40 含む） | 101（Shapes.cs・箱の面は手で列挙） | 76（Shapes.flix・winding 補正 facing を自作） |

- 破片・カメラ・雷は 3 本とも自前で書いた量が近い（15〜29 行）。engine に粒子や tween の部品があるのは Godot（Tween）だけで、flix と Unity は毎コマの更新式を手で書く（flix は純関数＋record で、Godot・Unity は dict・MonoBehaviour に状態を置く）。差が出たのは音で、flix は snd.star が op.pulse・mus.chords・mus.arp・mus.drums を持つため BGM 2 曲が 8 行ほどで済み、波形を数式で書く Godot・Unity の 1/3 の行数。
- 見た目の行数が少ないほど絵が良いわけではない: flix の雷は点線風で、箱を並べる粗い作り。逆に Godot・Unity は連続した形（箱の折れ線・LineRenderer）。

### 総評

必須の見た目・音は 3 本とも入るが、手触りは Unity（反動・Deny 音・ズームを除く）と flix（足の跳ね・敵の作り込み・BGM 2 曲・Doc で直せる光とカメラ）、絵の立体感は Unity が最も出ており flix は影と継ぎ目が薄く平らに見える。SPEC 以上の差は小さく、flix の優位は「音の道具」と「敵の形の細かさ」、弱みは「塔の頭が回らない・向きの補間無し・UI の hover 無し・盤の見え方」。
