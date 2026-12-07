# plugin-save 引き継ぎメモ（2026-12-07）

## 段 1（事実）— 済み
- 読んだ: ~/Desktop/engine-bench/{flix/rpg,spike/b,spike/s1end-b}/src/Saves.flix（78・65・65 行）。spike/c1・c2 の src に Saves.flix は無い（Save の語 0）。
- 読んだ: templates/rpg-starter/src/Saves.flix（約 105 行）・Main.flix（addOutput 16〜18 行）・sound-novel-starter/src/Saves.flix（394 行・backupPath と keepRefused を自前）。game-starter・3d はセーブ無し。
- engine: docs/save-compat.md・docs/api-digest/engine_world.md（SaveFormat・SaveManager・Persistence・App.Output・addOutput・Flow.SaveRoundTrip）・engine.md（JsonCodec: 読む口は揃い、書く口は無い）・docs/flow.md 228〜（門）。
- **決めの要**: `App.Output.write` は `\ Fs.FileWrite` だけ。`SaveFormat.save` は `Fs.FileRead` も要る → addOutput から呼べない。どの starter も SaveFormat を使っていないのはこのため（推測。docs は理由を書いていない）。
- jsonl（python3 -I で Bash の呼びを抜いた。生の数 C1 18・C2 18・B 13）: 問いは §1.4 に書いた。人の言う C1 約 10・C2 約 5 と数え方が違う。
- refactor は使っていない（java を使うため）。.flix への grep は 2 回（hook に止められた後 1 回通した）。

## 段 2（形）— 済み
- plugins/README.md・vitals・grid-move の plugin.json・Plugin.flix・Plugin/Vitals.flix・テストの形を読んで合わせた。pub は全部テストが呼ぶ（plugin-samples の `pub-no-caller` の注意）。
- plans/plugin.md の #16（SaveFormat・SaveManager・Persistence で書く案）は実物で採れない（§0・§1.2）。plugin.md 側の行はまだ直していない（人の了承後に 1 行直す）。
- summary 122 字。keywords は guide 側（agents-pack/guide/）で足す。

## 段 3（測り方）— 済み（plans/plugin-save.md §6）
- 比べる相手 C1・C2。C1・C2 はまだセーブに入っていない（Saves.flix 無し）ので、S1 は `[check] OK` で切る。

## 残り
- レビュー（opus）→ 人へ相談（§8 の問 1 は特に）→ S1 以降。

## 第 2 版（review1 70 点の反映・済み）
- 第 1 版は scratchpad の plugin-save.v1.md。必ず直す 6 点は計画冒頭の対応表。
- 設計の変更: load は FileRead だけ・Opened{state,pending}・門 Open/Keep/Block・request が Keep を使い切る・write は非 pub・list を消す・Codec は Format を直に受ける・道は SaveManager.slotPath。
- 数え直し（同じ式を C1・C2・B に）: 触れた応答→書いた応答・見に行った回 C1 17（17→98）・C2 10（10→106）・B 8（21→102）。ex2.py は scratchpad。
- C2 の src/Save.flix（77 行）は SaveFormat.wrap/decodeText と encodeList/encodeStringMap を使うが、控え・未来の版は無く `let _ = forM` で書く。
- 測る版: worktree agent-a9cf9cc8220f86d89（コミット 0fb9f6e8f）＋plugins/save（案 B）。

## 第 3 版（review2 80 点の反映・済み）
- 第 2 版は scratchpad の plugin-save.v2.md。上位 3 点（R1 Keep 常持ち・R2R3 測る版と D1D2・R4 Game.app の本文）と §8 を 4 問に整理。
- 設計の変更: none(slot)・request(value, pending)・Keep は使い切らず write が毎回「控え→本体」・load が控えの道も読んで既にあれば Open・Pending の ToString は自前。

## 実装（S1〜S4・済み・2026-12-07）
- worktree: .claude/worktrees/agent-ac5a0fd7ddfa909f9・branch worktree-agent-ac5a0fd7ddfa909f9・commit 0b141b80c（本線へは未 merge）。
- engine: JsonCodec に encodeInt・encodeFloat・encodeString・encodeBool・encodeObject の 5 本（テスト 5 本は engine_world/test/TestJsonCodecEncode.flix）。
  engine/test に置くと layers の規則に当たらず、例外は足せないので、`Json` の頭が当たる engine_world/test へ置いた。
- plugins/save: pub def 9（make・textOf・parse・load・none・request・lastRequested・isBlocked・output）＋型 Codec・Loaded・Opened・Pending。テスト 25 本（計画の 14 を 1 テスト 1 アサートで分けた）。
- 計画との違い: ① Gate.Block は版を持たない（IO で読めない時も書かない物にするため）。Refused の版は state 側。② 読む時 NotFound 以外のエラーは Broken＋Block。③ テストの Toy は record が Eq を持たないので (Int32, String) の組。④ lint の test-branch・test-calc を避け、writesOf の結果は (道, 字) の組をそのまま比べた。
- 試しのゲーム（scratchpad/saveprobe）: new-game は engine の未コミットの差で止まるので先に make sync-engine-full。plugin add → check OK・make test 46 緑・make lint 緑。guide セーブ・plugin list に出る。
- 未確認（計画の S3 実機）: 起動→保存→再起動の実機 3 つ。Controls.loadDocs へ load をつなぐ所（S2 の Res に Opened を置く形）も試しのゲームでは World の pending だけつないだ。
- guide: test-flow.md に「ゲームにセーブ…を足す」の行を足し「形を変える」の行を Plugin 向けに、plugin.md に表 1 行と keywords。docs/save-compat.md の末尾に節。plans/plugin.md #16 の 1 行はまだ直していない（人の了承後）。

## レビュー（78 点）への追いコミット 7c8aef955（2026-12-07）
- H1: Plugin.Save.restart(pending)（rev と last だけ消し門を残す）。none の doc は「テストと load の前だけ」。pub は def 10 本。
- M1: Loaded に Unreadable(String) を足し、IO で読めない時は Unreadable＋Block。Broken は形違い（控えてから書ける）だけ。
- テスト: plugins/save は 25→36 本（Unreadable・IO エラーで Block・書かない・控えが書けない時は本体を書かない・本体が書けなくても落ちない＋警告 1 行・restart 3 本）。書けない時の警告は LogCapture で受ける（stderr に出るとテストが FAIL になる）。
- encodeFloat は NaN・無限大で null（engine_world/test の TestJsonCodecEncode に 1 本）。
- 試しのゲーム: S2 は Controls.loadDocs で load → Res.save → Game.app の World.withSave。新しく始める所は World.restart（restart で持ち越し）。usage は `{ pending = … | w }` に直し load の置き場も 1 行足した。plugin.md は「engine の docs/save-compat.md」。
- S3 実機（bin/fge headless SaveProbe.*・本物の Fs）: ① 保存 → 再起動で Found(42) ② 版 1 の字を版 2 の形式で load → Found・書くと .v1.bak に元の字・本体は版 2 ③ 版 2 のセーブを版 1 で load → Refused(2)・blocked=true・request しても本体は変わらず。
- 試しのゲームの lint は SaveProbe の pub 3 本が pub-no-caller（確かめ用の入口なので放置）。Plugin 側は緑。
