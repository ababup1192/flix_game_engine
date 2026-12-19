# ドット絵のサイズと色を選ぶ

「ファミコン風」は画面を決める手がかり。描き込みは、実際に顔や手に割ける画素数で決める。横幅 320px のゲームでも、マップの人、戦闘の人、会話の顔は別々に設計できる。

## 機種別の目安

画面は出力例。色はデータの単位ごとに示す。複数のスプライトを組み合わせたキャラや、画面全体の色数とは区別する。

| 作風 | 画面例 | 色を選ぶ単位 | 作画で試すこと |
|---|---|---|---|
| ファミコン | 256×240 | スプライトは4組から1組を選択。各組は可視3色と透明。背景用は別に4組 | 暗い輪郭色を目やベルトにも使い、髪や服の外形で区別する。[NESdev 解像度](https://www.nesdev.org/NESTechFAQ.htm)・[パレット](https://www.nesdev.org/wiki/PPU_palettes) |
| スーパーファミコン | 256×224 | 256項目の色メモリ。スプライトは8組から1組、16項目のうち先頭は透明 | 髪、肌、服の暗部を共有し、顔と手に明るさを残す。[表示方式](https://www.copetti.org/writings/consoles/super-nintendo/)・[SNESdev パレット](https://snes.nesdev.org/wiki/Palettes)・[スプライト](https://snes.nesdev.org/wiki/Sprites) |
| PCエンジン | 256×224 など | 9ビットの色空間。背景とスプライトに各16組、1組16項目 | 近い色を整理し、花と枝、肌と衣装など材質別の色のまとまりを作る。[映像回路とパレット](https://classic.copetti.org/writings/consoles/pc-engine/) |
| 初代PlayStation | 320×240 など | テクスチャは4ビットまたは8ビットのインデックス色、あるいは直接色。インデックス色は16または256項目 | 小さな駒と大きな顔絵で別のパレットを試す。[GPU仕様](https://psx-spx.consoledev.net/graphicsprocessingunitgpu/)・[テクスチャと色](https://www.copetti.org/writings/consoles/playstation/) |
| フリー | 作品に合わせる | 画面・素材ごとに決める | 広い画面でも人物が小さければ小さい絵の手法を使う。大きな背景は遠近と光の範囲から決める |

実機互換を求められた場合はタイルごとの属性、横一列に置ける数、表示モードなども個別に確認する。この表は画風を選ぶための資料。エンジンの画面検査で数える実効色は、元の色票の項目数とは一致しない。

## 同じ題材を異なるサイズで描く

以下の寸法は比較のための作例案。機種ごとの制限ではない。髪を結んだ旅人が提灯を掲げ、風に揺れる木を見上げる一場面で比べる。

| 対象 | 残す情報 | 確かめ方 |
|---|---|---|
| 全身 16×16 | 髪の特徴、顔の向き、胴から離れた灯り | 反転したときにも見上げる姿勢が伝わるか |
| 全身 24×32 | 顔と手の色面、袖の陰、脚の踏み替え | 背景を明暗で替えても手と提灯が読めるか |
| 全身 48×64 | 頬の向き、握る指の塊、布の折れと反射光 | 火の強弱で袖と頬に落ちる色が変わるか |
| 全身 96×96 以上 | 骨格、短縮、素材の違い、動いた時の量感 | 連続コマで顔や関節の位置が跳ねないか |
| 会話の顔・大判背景 | 顔はまぶたと視線、背景は光の広がりと奥行き | 実寸で表情を読む。縮小して主役への視線が保たれるか見る |

## 技法の出典

- [任天堂・宮本茂氏](https://iwataasks.nintendo.com/interviews/wii/nsmb/0/1/) は小さい人物の頭身と顔の可読性を説明している。[渋谷員子氏](https://yourclip.life/post/20200722interview/) は髪や服などの面を置き、削りながら必要な線を選ぶ。個性を伝える箇所を優先する。
- [Derek Yu](https://derekyu.com/makegames/pixelart.html) は96×96と32×32を描き分ける。小さい絵では輪郭が陰影のための面積を奪う。[Cure](https://pixeljoint.com/forum/forum_posts.asp?TID=11299) は色の塊、縞、輪郭に沿った機械的な陰影の問題を解説している。
- 大きな人物は [SNKの制作工程](https://kofaniv.snk-corp.co.jp/info/15th_anniv/2d_dot/creation/) のように立体の動きを下絵にできる。顔の各部と髪の整理は [SLYNYRDの顔と髪](https://www.slynyrd.com/blog/2020/7/28/pixelblog-29-anime-faces-and-hair) を参照。
- 木は [樹冠全体の明暗](https://www.slynyrd.com/blog/2019/3/7/pixelblog-15-plant-life) から形を取り、[風の作例](https://www.slynyrd.com/blog/2021/7/16/pixelblog-33-wind-effects) のように葉の塊を時間差で動かす。[炎と照り返し](https://www.slynyrd.com/blog/2023/7/21/pixelblog-45-bricks-walls-doors-and-more) は別の間隔で描き替えられる。
- 背景の動きは [Mark Ferrari の作例](https://www.effectgames.com/demos/canvascycle/) と [技術解説](https://www.effectgames.com/effect/article-Old_School_Color_Cycling_with_HTML5.html) を参照。色が循環する範囲を、水流や反射の形に合わせて設計している。
