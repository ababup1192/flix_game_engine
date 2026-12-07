# rpg-common-parts 引き継ぎメモ（読むだけの調べ）

スクリプト: /private/tmp/claude-501/s/836985953111/scratchpad/rpg/（fn.py = 関数ごとの字・cls.py = 種類への振り分け・tally.py = 集計）。
材料: スパイク e1・e2・d2 の **今のファイル**（S1 の組み直しはしていない）。写し元の違い: write-volume は S1 時点（本体の書き込みの字・平均 141k）、こちらは今の src の全文字（src/*.flix 合計 平均 148.6k）。
.flix の字数は関数・型・enum 単位（先頭の /// と // コメントを含む）。宣言の外（use・先頭コメント・mod の括弧）は HDR（平均 4.3k）。
Plugin/（Save・GridMove の写し 10.4k）はプラグイン由来で書いていないので分母から除く → 分母 138.3k。

## 段 1 分ける（3 本の平均字。e1 / e2 / d2）
- 戦闘の進み BF 6.7k（6.4/5.8/7.9）: Phase・コマンドメニュー・文送り・文の列
- 戦闘の行動の中身 BX 7.3k（7.8/7.5/6.8）: 攻撃・呪文・道具・逃走・勝利・敵の番（規則）
- ダメージ・乱数 BD 0.7k（0.4/0.7/1.1）: Rng.flix・Dice.flix 含む
- 敵の種類・結果 enum BS 0.8k（固有）
- 戦闘の絵 BV 5.1k（5.2/5.3/4.8）
- キャラ・持ち物 PT 4.0k（4.8/3.9/3.4）
- 会話 TK 4.4k（4.5/3.7/5.0。d2 は Play.flix の中）
- 店 SH 3.0k（3.4/2.7/2.9。d2 は Party.buy と Play.shopStep）
- セーブの値 SV 2.4k（2.8/2.1/2.2）
- 地図の読み込み MP 6.6k（8.2/5.1/6.5。MapDoc を含む）・地図の固有（タイル→絵・NPC）MU 2.4k（2.0/5.2/0。d2 は JSON の凡例なので 0）
- 移動・探索 MV 4.8k（4.1/3.7/6.5）
- 地図の描き TV 4.6k（4.8/4.6/4.4）
- 窓・一覧・字・カーソル WN 3.4k・状態の窓 HB 0.6k・会話の窓 WD 0.5k
- 窓を組む画面 VP 3.8k（店の窓・持ち物の窓・会話の窓の組み立て）
- タイトル・エンディング TT 4.4k
- 場面切り替え・World SC 6.8k・イベント EV 8.4k（d2 は 3.4k）→ ゲーム固有
- 骨組み SK 19.4k（Controls・Game・Res・Pad・ZOrder・Main・Sound と Doc の DocRow/Keys/Theme）→ スターター由来
- Doc の値 DOCV 18.0k・開発の道具 DEV 13.6k → 対象外
- 合計 平均 148.6k（Plugin 写し 10.4k を引くと 138.3k）

## 段 2 共通の見積もり
→ plans/rpg-common-parts.md の表。

## 段 3 並べた所（読んだ箇所）
- 戦闘: e1 Battle 全部・e2 Battle 前半・d2 stepCommand/stepList。3 本とも Phase = Command / Spells / Items / 文を見せる、文の列（e1 Beat・e2 Msg・d2 Beat）、1 ターン = 主人公の行い → 敵が生きていれば敵の行い → 終わり方。
- 店: e1 Shop・e2 Shop・d2 Play.shopStep。cursor・3 品 + やめる・note・金の足りない・持ちすぎ。
- 会話: e1 Talk・e2 Talk・d2 Play.startTalk〜lines。Yarn の出来事を 1 つずつ・選択肢のカーソル。
- 窓: e1 PanelView・e2 ViewUi・d2 ViewUi。window・label・labelRight・wrapped・cursor・menu。
- 地図: e1 Maps.levelOf・e2 Maps.levelOf・d2 MapDoc.mapOf・3 本の tiles 描き。
- 引いた回数: bin/fge guide 12 回・module 2 回・api 2 回（UiMenu・UiDialog）・refactor 0 回（java を回さない指示のため）。.flix への grep: engine には 0 回。ゲームの .flix に 1 回流したが hook に止められ、sed で読み直した（ゲームのコードなので問題なし）。
