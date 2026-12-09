# C の引き継ぎ（§7）
- schema: game-starter・game-starter-3d の textures・sounds へ label（text・order 4）を足した。ほかのテンプレ（hd2d・retro3d・rpg・tidepool・sound-novel）は未変更。bench/dialogue_sample は未確認。
- docs/audio.md の sounds の表へ label 1 行。
- Go の読み手: exportProject は普通の Unmarshal（知らない欄は無視）。DisallowUnknownFields は web の下位欄だけで sounds・textures は無関係。snd build は差し込みで既存行を触らない。落とす所なし。snd に test を 1 本足した。
- Studio の保存（Flix 側）が知らない欄を残すかは java を回さず未検証（欄がスキーマにあるので label は残る見込み）。
