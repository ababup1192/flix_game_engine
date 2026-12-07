# plugin-samples 引き継ぎメモ

## 段 1 調べて選ぶ（計画を書く）済み
- 読んだ: plugin.md・plugin.notes.md・skeleton §4・row-contract §0〜§2・templates-out §3・§6・scopes.go の PluginDecl・game-starter の骨組み。engine の Grid・GridSearch・GridRay・TileState・Dir4・Curve・CameraRig・PhysicsWorld2d・CharacterBody3d を `--cached` で確認。
- 決め: 4 個（grid-move・grid-pick・platformer-body・vitals）全部 `code: copy`・engine の pub 0・手で写す（plugin add は作らない）。platformer は剛体でなくタイル当たりの純粋関数（engine に 2D の CharacterBody は無い）。
- 要注意: 2D の骨組みに src/Plugin.flix（pub mod Plugin {}）が無い・写した Plugin にゲームの lint（pub-no-caller など）が当たる・project.schema.json に plugins の欄があるか未確認・debug/ は git に入るので置き場に使わない。
- 次: レビュー（別の担当）→ 人の 2 問 → S3（vitals から）。

## 第 1 レビュー（opus・12-07）済み: plans/plugin-samples.review1.md・76 点。選び（4 個）と engine の口は合っていた（Grid・GridSearch・TileState・Curve を show で確認）。必ず直す 5: ①pub-no-caller と全部写す Plugin のぶつかり（lint の数え方を見て、駄目なら src/Plugin/** を外す案を人へ）②plugin.json の files を消し plugin.md §2.2 の 6 欄に ③テストはゲームの Mod を引かず写したての game-starter に 1 個で緑 ④pub の升は Grid.Cell にそろえ tuple は中に閉じる・push は押した箱の前後を返す ⑤§8 の 2 問は決定済みへ・guide の行は plugin add ができるまで足さない。
- 次: 親が 5 点を直して第 2 レビュー。任意: 合格線は flow・作る間の元はゲーム 1 つ・plugins/**/*.flix を engine の検査が拾うか S5 の頭で確かめる・画風は担当が決める。

## 第 2 版（review1 76 点の必ず直す 5 点と任意）済み
- 直し: S3a（lint の数え方）を足し駄目なら src/Plugin/** を外す案を問い 1 つに・plugin.json は 6 欄（files を消す）・テストは骨組みに 1 個足して緑・pub は Grid.Cell（push は押した箱の前後を返す）・§8 の 2 問は決定済み・guide の行は足さず README に「手で写す」。
- 任意: 合格線は flow・元はゲーム 1 つ（S5 で 1 回 plugins/ へ）・S5 の頭で plugins/ の .flix の拾いを確認・画風は担当が決める・画素の行は書き直し・vitals の理由 2 点・Settings の単位と dt の上限・口を持たない Plugin。

## 人の指示（12-07）
- Plugin を作る時に engine の拡張（engine/・engine_world などの pub の追加・変更）が要る物は、作る前に人へ相談する。見つけたらその Plugin で止めて報告。
- 第 2 レビュー（opus・12-07）済み: plans/plugin-samples.review2.md・84 点。review1 の必ず 5 点と任意は全部直った。人の指示（engine の拡張は作る前に相談）は §7 だけで §6 の段・合格線・依頼文に無い → S3・S4 に止まる条件・合格線に engine の .flix 差分 0・pub-no-caller の規則が engine 側なら相談の対象、を実装前に足す。

## 実装（sonnet・12-07）S3a・vitals・grid-move・crate-push 済み
- S3a: `pub-no-caller` は**ゲームの lint/rules.flix（テンプレ）**の規則で engine 側ではない（engine/go に無い）。数えるのは「外の mod からの呼び」で **test/ の呼びも数える**（Vitals.heal は test だけが呼ぶが赤にならない）。写した Plugin の pub は全部テストが呼ぶ形にすれば `src/Plugin/**` を外す必要は無い。問いは出さない。
- Flix の罠: `from` は予約語（欄名にできない）・record の別名（Grid.Cell・Vec2）は Eq/Order/ToString を持たない（Set・==・assertEq に直接載せられない）→ 箱の集まりは List[Grid.Cell] と `GridMove.hasCell`・test は欄ごとに比べる。テストから使うには `pub mod Plugin.X`。`Sort.sortStableBy` は `use fge::Sort`。
- crate-push（/Users/abab/Desktop/plugin-samples/crate-push）: check・test 55・lint・render-all・flow 4 本が緑。engine の .flix 差分 0。画風は 4 色（AGENTS.local.md に記載）。
- grid-pick/tiny-tactics: check・test・lint・flow・render-all 緑（knight の 16x16 sprite を足した）。engine 差分 0。
- platformer-body/hop-run: 同じく緑（flow clear は hold right と jump を同時に押して 2.8 秒で旗に着く）。Plugin 4 本を新しい game-starter（_fresh2）へ 1 本ずつ足して test・lint 緑。
- S5: plugins/ へ写した（plugin.json 6 欄・README）。forbid・max-lines・refactor 索引・check-refs は plugins/ を見ない（見る道が要るなら人へ）。jargon は git add 後に走り緑。
