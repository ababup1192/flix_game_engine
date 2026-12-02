# spine_spike — Spine の書き出しを自前で読んで 2D の骨アニメを描く試作

`make render` で `debug/spine_wave.gif` と `debug/frames/spine_wave/*.png` を描き出す（CPU の headless・約 10 秒）。

| ファイル | 中身 |
|---|---|
| `assets/doll.json` | 自作の skeleton（Spine 4.x の JSON の形）。骨 12・slot 10・アニメ `wave` 1 本 |
| `assets/doll.atlas` / `doll.png` | 自作の部品の絵と atlas（`make atlas` で `tools/make_atlas.py` から作り直す） |
| `src/SpineDoc.flix` | skeleton の JSON と atlas のテキストを読む |
| `src/SpinePose.flix` | 時刻 t の骨の行列と、描く絵の並びを計算する |
| `src/SpineRender.flix` | `Render.Item.Sprite`（切り出し・中心・回転・倍率）に写して `HeadlessRender.renderGif` で描く |

## 読めるもの・読まないもの

- 読む: bones（x・y・rotation・scaleX・scaleY）・slots（描く順・色と透明度・setup の絵）・default skin の region・
  animations の bones の rotate / translate / scale（linear・stepped・4.x のベジェの curve）・slots の attachment と alpha / rgba の透明度
- 読まない: mesh・deform・IK・transform / path の制約・shear・inherit（いつも normal）・skin の切り替え・
  slot の rgb の色のタイムライン・draw order のタイムライン・events・アニメどうしの混ぜ・atlas の rotate と offsets・
  3.x の 0..1 に揃えた curve・バイナリ（.skel）

## ライセンスの注意

- 読み手は公開された形式の説明（esotericsoftware.com の JSON・atlas の形式の頁）だけから書いた。Spine Runtimes の
  コードは読んでも写してもいない。見本の skeleton と絵も自作で、Esoteric の見本の素材は使っていない。
- Spine Runtimes のライセンスは、ランタイムを組み込んだ製品の使い手それぞれに Spine Editor のライセンスを求める。
  自前の読み手はランタイムの派生物ではないのでこの条項の外と読めるが、ライセンス本文は独立した読み手に触れていない。
  法的な判断ではない。
- エディタで作ったデータそのものの扱いは Spine Editor のライセンスの側の話なので、製品で配る前に本文を確かめる。

## 立ち絵（`make heroine`）

`assets/heroine/` の絵は、ChatGPT.app 同梱の codex CLI（built-in の画像生成）が描いた立ち絵 1 枚と、同じ絵の編集の差分
（目を閉じた・口を開けた・頭と髪だけ・体だけ・手を上げた・腕を消した体・上げた腕だけ）から、`tools/make_heroine.py`
（`make heroine-parts`）が切り出す。codex への依頼文と元の絵は `art_src/`（git の外）。
骨は 7 本（体・首・頭・左右の房・二の腕・前腕）、アニメは `idle`（呼吸・頭・房の遅れた揺れ・まばたき・口パク）と `wave`（腕を体の前から振り上げて手を振る）。
腕は 1 枚を線で割らず、関節の丸みまで描き込んだ二の腕と前腕のパーツ（codex）を使う（割った 1 枚では、前腕を振ると陰だった所が空く）。
下ろした腕と上げた腕は、slot の alpha のクロスフェードで差し替える（腕を消した体を下に敷くので、変わるのは腕の所だけ）。

## メッシュのサンプル部屋（`make mesh-room`）

Spine を通さず `Render.texturedPolygon` を直に使う見本を 6 つ並べる（`src/MeshRoom.flix`・4 秒で 1 周）。
旗（頂点を波で揺らす）・水面（頂点は止めて uv を揺らす）・スライム（足元を止めて伸び縮み）・
帯の軌跡（動く点の過去の位置を帯にする）・カードめくり（手前ほど大きく写す疑似遠近）・割れるガラス（三角形 1 枚を 1 個にして飛ばす）。
絵は codex に描かせた `art_src/mesh_room/`（git の外）を `make mesh-room-art` が `assets/mesh_room/` へ縮める。
