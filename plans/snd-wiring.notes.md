# snd-wiring 引き継ぎメモ

## 段 1 事実（済）
- swap は実在しない: `bin/fge swap` も go の口も無い。「アセットを切り替える（picks / swap / promote）」は Studio（別製品・このリポジトリに無い）の画面の操作（docs/glossary.md「アトリエ」）。
  文言の元は bin/lint-rules/hooks.json の assetGuard.message と go/internal/snd/spec.go:106・go/internal/px/spec.go:280 のエラー文。
- asset-guard は `cp atelier/… assets/…`（bashCopy）を止める。AI が素材を assets/ へ写す道は無く、行き止まり。
- 実際の道（C1・C2 とも）: project.json の `sounds[].path` を `atelier/sfx/x.wav` のまま書く。実行時（ProjectLoader は root 相対）も web 書き出し（exportweb_bundle.go checkAssetPath はファイルの在否だけ）も通る。
  doc-shape は atelier/ を見ない。bin/fge audio は「論理名 = WAV の茎」と「sounds にある・コードのリテラルにある」を見るだけ。
- snd build: go/internal/snd/run.go cmdBuild → buildPaths → buildSpec（build.go）。WAV は spec の target（assets/ 下は不可・atelier/ を使う）へ書くだけで、project.json は触らない。
  spec は kind（ui・sfx・bgm）・loop_start_ms・channels を持つ（spec.go）。
- 型: engine_world の `Sfx[s]`（play）・`Sfx.collect(nameOf, f)`・`Loop[s]`（hold）・`Loop.collect`。名前へ写す関数は手書き。
  templates に Sfx[s]・Loop[s] を使う例は無い（grep 0）。C2 は enum Shot・Song と shotName・songName を手で書いたが Sfx[Shot] は使わず（2 つとも手で 12+5 case）。C1 は文字列のまま。
- 既存の音: game-starter・game-starter-3d とも project.json `"sounds": []`・art/ も音も無い。retro3d-horror-starter に `mod Sounds`（src/Sounds.flix・手書き）がある → 生成物の Mod 名を Sounds にすると衝突する。
- 記録（C1 180 応答・C2 109 応答）: 音のために engine の docs・api を読んだのは C1 の 20〜25（6 回）・C2 の 28〜34（7 回）。swap の字は記録に出ない（その版の hook 文言は別の表現）が、engine-bench-s2.md が RPG 9 呼び・PF 6 呼びの「採用の口探し」を記録済み。
  音の配線の手: C1 は sounds を python で書き（102）、C2 は Audio.flix に 12+5 case の enum と写像を手書き（78）。

## 段 2 設計 → plans/snd-wiring.md
## 段 3 測り → plans/snd-wiring.md の「測り」

## 第 2 版の追記（レビュー 1 への対応）
- Studio のソースを探した: このリポジトリに無い（go/internal/dashboard・proposal の picks は提案の返信で別物）。~/Desktop は engine-bench・flix_game_engine・plugin-samples のみ・/Applications に無い → 未確認。docs/glossary.md の「スロット」「これを使う」の行が唯一の手がかり（写して候補を消す、と読める）。
- 文言の 3 か所の元・pub-no-caller・audio の警告・schema label の食い違いはレビュー 1 で確認済み。第 2 版で §1・§2・§4・§5 を書き直した。

## 段 ①（文言の直し）実装 担当メモ
- worktree agent-a78ba932f4037423c の commit 451641f23。hooks.json assetGuard.message・snd/spec.go・px/spec.go の swap を消し、docs/audio.md 最短手順と agents-pack/guide/time-audio.md に 1 行足した。
- px 側は swap の字だけ消した（atelier/ のままの手順は未確認）。go test snd・px・agentdocs・hooks は緑。
