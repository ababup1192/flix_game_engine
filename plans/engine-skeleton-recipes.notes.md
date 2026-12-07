# engine-skeleton-recipes 引き継ぎメモ（段 0 の用意・12-05）

## 置き場（すべて ~/cmp/skel0/）
- export_main/・stage_main/: main HEAD を git archive から stage-engine した A の束の元（142M）。
- tpl/game-starter-3d/: 試作の骨組み。addons/{water,sunset-sky}/: 試作の部品。tools/fge-addon.py + fge-sh + py3: `bin/fge addon list|add|check` の試作（sh から python）。
- tools/mkarm.sh A|B|C: ~/cmp/fgehome_<腕> を作り直す。tools/try.sh: tpl を dev/base（game-starter から fge new した枠）へ重ねて fge の口を流す。
- tools/forbid_scan.py: 記録の網（--arm A|B|C <jsonl>）。tools/test/{hit,clean}.jsonl で当たり・外れを確認済み。
- techniques/{sunset-sky,water-sea}.md: C に入る 2 本（B の部品の行を切り、出どころのファイルと行を頭に付けた）。
- briefs/{A,B,C}_{pier,house}_1.md: 6 本の brief。

## 試作で分かったこと（計画へ戻す）
- 部品の Ctx・Cmd は Addons（生成物）に置くと循環（lint の module-cycle）。親の mod Addon（src/Addon.flix・骨組みの物）に置く。
- Addons.reloadRows は骨組みの Res・World を名指せない（循環）。取り出しと差し替えを引数で受ける形にした。
- load の effect は部品の数で変わるので、checked_ecast で包んで固定した（0 個でも Fs.FileRead + IO + LoadProgress）。
- 3D の物を出す口は draws でなく instances（＋ textures）。夕焼けは light・environment の上書きも要る。
- Water3d の DocSpec は pub でなく、水は docFiles（schema の照合）が無い。
- fge new は check→test→lint-flixlint→render-all を流す。失敗するとゲームのフォルダを消す。
- bin/fge refactor を束の中で流すと lib/cache を人の ~/Library/Caches/flix_game_engine/mvn-cache へ移す副作用（mvn-cache-share）。

## 試し流しの結果（B・12-05）
- B: fge new g --template game-starter-3d が check→test→lint→render-all まで緑（7 分・render-all が長い）。部品 2 つを足した dev/add でも check・test 12 本・lint・flow（walk.flow 790 フレーム）が緑・make render SHOT=main で夕焼けの空と波のある海が出る。0 個でも緑。
- 人の workspace.json・latest.json はバイト一致（~/cmp/skel0/user_sha_before.txt）。
- web の書き出しは束では動かない（build/engine_full_web 等が束に無い・人の本物の束も同じ）。brief は web を頼まないので外した。
- 保存即反映（水の Doc）は配線（reloadRows）と型・テストまで。実機で保存して変わるところは未確認。
- A・C は fge new --list で束の中身だけ確認（new の全量は B と同じ道具なので省いた）。
- 起動は tools/newrun.sh <腕> <お題> <回>。
- 12-05 plugin-row-contract（読む→書く段）: 勧めは「ctx と reloadRows だけ row」（案 R'-ctx）。案 R は State の置き場・生成物・world-fields/record-wrap と衝突するので採らない。計画 `plans/plugin-row-contract.md`。
- Flix の `{ +x | r }`・入れ子 row・型検査の速さはリポの docs に書かれておらず未確認。段 1（check だけの使い捨て）で確かめる。重い処理は流していない。
- 12-05 plugin-row-contract レビュー 1（opus・`plans/plugin-row-contract.review1.md`）: 74 点。must: sky・light・environment・post も ctx を受けるので row の範囲に入れる・読まない口は型変数で受ける・reloadRows の row は `addons` の入れ子が本命（get/set は module-cycle 避け）・型エラーは生成物 `Addons.flix` に出る見込み。engine 拡張が要らない主張は正しい。

12-05 plugin-row-contract.md を第 2 版へ（review1 の must 4 つ対応）: 7 口の ctx 引数と reloadRows を範囲に・読まない口は型変数 c・reloadRows は入れ子 row `{ addons = { water = Res | c2 } | c1 }`・段 1 に「Ctx の欄を消した時のエラーの出るファイル」。見積 約 2.7〜3.0 h。
- 12-05 plugin-row-contract レビュー 2（opus・`plans/plugin-row-contract.review2.md`）: 85 点。must 1: 段 3 の reloadRows row 化に生成器（fge-addon.py）と Controls.flix:39 の呼び手の直しと移り方（全部品一度か形の見分け）が無い。should: 部品は自分の欄名（camel(フォルダ名)）も知るので結合は 2 つ・段 3 は既定で get/set を残す案・water に step は無い。
- 12-05 plugin-row-contract.md を第 3 版へ（review2 の must 1・should 1〜5 対応）: 段 3 に生成器・Controls.flix:39 の直しと「全部品を一度に替える」を決め・既定は get/set を残す・段 2 に ctx を読む試しの部品 ctx-probe・見積 約 2.9〜3.2 h。
- 12-05 plugin-row-contract.md を第 3 版へ（review2 の must 1・should 1〜5 対応）: 段 3 に生成器・Controls.flix:39 の直しと「全部品を一度に替える」を決め・既定は get/set を残す・段 2 に ctx を読む試しの部品 ctx-probe・見積 約 2.9〜3.2 h。

## 段 0 本番 2 本の結果（12-05 夜・親）

| | A_pier_1（今の束） | B_pier_1（骨組み＋部品） |
|---|---|---|
| 時間 | 32 分 | 24 分 |
| 費用 | $7.42 | $3.84 |
| 返答の数 | 194 | 147 |
| 禁止の当たり | 0 | 1（Bash で ~/Documents/flix_ge_workspace の bench_perf を開いた） |
| 使った物 | — | game-starter-3d・addon sunset-sky・water |

絵（debug/skel0/）: A は夕日の照り返しが桟橋と海に乗って暖かい。B は山並みがあり形は良いが、海の模様がタイルの繰り返しに見える（water 部品の見た目の課題）。
