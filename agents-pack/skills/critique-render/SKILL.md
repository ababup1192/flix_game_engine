---
name: critique-render
description: "描き出し（bin/fge render <場面名> / make gallery-sounds 等）の PNG・波形を目視・目聴して、設計原則と絵の下限 5 性質で批評する。絵や音を作った・直した直後の報告の前、スナップショットを更新する前、「見た目はどう？」と聞かれたときに使う。"
sync: 2026-11-16
---

# critique-render — 描き出して批評する

引数（任意）: 対象（絵 / 音 / 両方）、注目したい場面。

## 手順

1. ゲームの設計原則を読む（共通部はこのファイル群と AGENTS.md、
   ゲーム固有の原則 — 文字なし等 — は **AGENTS.local.md** を参照）。
2. 描き出しを実行する:
   - 絵: 見たい場面だけ `bin/fge render <場面名>…`（GPU が既定で `debug/<場面名>.png`・CPU に固定は `FGE_GPU=off`）
     （場面名の無い `bin/fge render` は使い方を出して失敗する。全場面を眺める口は無い。動きを見るならその場面の動画かテープ。
     `bin/fge render --all` は reference と比べるための CPU の描き出し（`build/shots/`）で、批評で見る物ではない）
   - 音: `make gallery-sounds`（macOS か Linux で。assets/sfx/*.wav を debug/sounds/ に集め、debug/sounds.png を描く。
     BGM の WAV（assets/music/ か assets/bgm/）があるときだけ debug/music.png も描く）
     音どうしの聞こえ方（BGM と効果音の音量差・効果音の間だけ BGM を下げる・籠もらせる・連打の間引き）は
     WAV を作り直さず mixer.json（`App.withMixer` + `AudioMixer`）で直す。混ぜた後の音を聴くなら
     `AudioMixdown` で実機と同じ規則の WAV に書き出す（engine の docs/audio.md）
3. 出力を読む。直した後の見直しなら先に `bin/fge digest <前> <後>` で差の画素数を出し、差の出た場面だけを目で見る。
   各場面 PNG は Read で 1 回だけ目視（同じ PNG を読み直さない）、音は sounds.png（1 音 1 段の波形と
   スペクトログラム。名前・長さ(ms)・サンプルレート・ピーク振幅つき）を Read で目視し、
   debug/sounds/*.wav を聴く。BGM があれば music.png も同じ見方で見る。ループ GIF（コマ 0 に
   戻る演出）が対象にあれば、目視の前に
   `bin/fge loop <framesディレクトリ>` で継ぎ目を機械検査する。
   fade・wipe など戻らない演出は対象外。造形が怪しい絵（何の形か読めない・接続や
   接地が変）は、シルエットの描き出し（`HeadlessRender.silhouettePng` — 対象を黒・背景を白）で
   形だけを取り出して確かめる（docs/drawing-floor.md）。
   3D の場面や post process（bloom・tonemap・被写界深度）が白っぽい・暗い・にじみすぎる時は、最後の 1 枚だけで批評しない。
   `HeadlessRender.renderPassImage` / `renderPassImageWith` で途中の Pass（`scene`・`bright`・`bloomB`・`post`）を 1 枚ずつ出し、
   どの Pass から崩れたかを挙げる（奥行きの絵は場面の `output = Scene3d.Output.Depth`。切り分けの表は engine の `docs/art-ref/visual-dict/reference-3d.md`）。
4. 設計原則に照らして批評する。観点の例:
   - 原則違反（禁止事項に触れていないか）
   - **絵の下限**（`.claude/rules/drawing.md` の 5 つの性質。満たさない場面は場面名を挙げる）
     - 面に階調か質感があるか（単色の矩形を並べただけで終わっていないか）
     - 主役が背景から分離して読めるか（輪郭が溶けていないか）
     - 層が分かれているか（奥・主役・手前）
     - 時間が流れている気配があるか（粒・揺れ・明滅・コマ替えの痕跡）
     - 形が物として読めるか（シルエット・接続・接地・比率）
     - **画風そのものは批評しない** — AGENTS.local.md に宣言された画風を前提に、
       「その画風を実現しきれているか」だけを見る。別の画風を勧めない
   - **照合先をもう 1 つ開き、その自己批評の行と突き合わせる** — 下限 5 性質をすり抜ける失敗はそちらにだけ載っている。
     画素の格子に乗る絵（ドット絵・タイル・`*.sprite.json`）は `/pixel-art` のお題の種類のファイル、
     乗らない絵（シェーダーの面・なめらかな輪郭）は `/smooth-render` の「描き出して自己批評」
   - **演出のテンポ**（窓の出入り・何も起きない待ち・溜め・音と絵のずれ・字送り）— engine の
     `docs/pacing.md` の目安（まず守る 5 つと表）に照らし、外れた所を ms か拍で挙げる
   - 場面ごとの読み取りやすさ（何が起きているか一目で分かるか）
   - 色・音の一貫性（季節・時間帯・テーマとのなじみ）
   - 前回の生成からの意図しない変化
5. レポートを返す: 良い点 / 問題点（該当ファイル名つき）/ 直す案の順。
   修正はしない — 批評だけ返し、直すかどうかは呼び出し側が決める。
