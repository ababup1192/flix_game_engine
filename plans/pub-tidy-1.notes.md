# pub-tidy-1 引き継ぎ
- 段 1（確かめ直し）: 外の 15 本は Desktop に無く、scratchpad/ext-repos の写し（今朝 07:15・.flix 707 本）で数えた。fge の関数を素の名前で取り込む形は 0 件で、`Mod.名前` の字の一致で漏れない。第 1 弾の名前は外・templates とも呼び 0。bench は 2 か所（webgpu_v2 の renderToImageFull・gl_parity のコメント）。数える口は scratchpad/pubtidy1/batch.py・cnt.py。
- 段 2（決まり）: 接尾辞の多数派は Of 294/309・At 67/70・On 11/16・With 40・For 9/11。違反の一覧は plans/pub-tidy-1.md の 2 章。
- 段 3（計画）: 第 1 弾は G0〜G6 の 7 組。merge #5・#11 は docs/clock.md と向きが逆なので第 2 弾（問い 1）。naming #7 の getKey は層の向きで消せない。改名は凍結の unusedPub に載る名前だと layers が止めるので除いた。SaveManager.slotPath は呼び手が消えるので test 1 本で参照を保つ。

- 人の決定（12-07・「おすすめで」）: ① 時刻の口は Clock.Time 版を本線（docs/clock.md と lint clock-old-sounds に合わせる・Float64 版は第 2 弾で旧名扱い）② G5（非 pub 化）は第 1 弾に入れる。G6（改名 34 名）はレビューで新しい名前が決まりに合うと認められた群だけ入れる ③ SaveManager.read・write は消さない（triage の P 判定どおり、ゲームのセーブの口として publicApi 側で扱う）。
- 第 1 レビュー（12-07・plans/pub-tidy-1.review1.md・72 点）: 人の決定 ③ で G2 は publicApi へ 2 本移すだけになる（slotPath の test は不要）・G6e の *Of 3 本は G0 に合うので外す・G6h は StateHash 4 本と physics.md まで・G4 の画素は前後とも sync-engine-full を先に流し GIF・VideoOut も比べる・G5 の入口は (posA, shapeA, posB, shapeB)・改名は手書きの移行メモへ。
- 第 2 版（12-07）: 人の決定 3 つと第 1 レビューの必ず直す 8 点を pub-tidy-1.md へ反映。G2 は SaveManager.read/write を publicApi へ移すだけ（凍結 299→297・publicApi 11→13）。G6 は 31 名（G6e は key→toKey のみ・G6c の touches は据え置き・G6h は 9 本）。0 章を引き直し: 消える pub 15（正味 −13）・非 pub 化 20・正味約 −75 行・約 11.8 h。
- 問いは 2 つ（推し付き）: G4 の RasterExtras を足す相談・G6h を入れるか。
- 第 2 レビュー（12-07・plans/pub-tidy-1.review2.md・84 点）: 8 点のうち 7 点は直った。必ず直す 5 点: G4 は VideoOut を flow-video のコマで・GIF の撮り方と覆う道の表 / G1 の list の形の test 2 本は消すと決める / getViewTransform→viewTransformOf と G0 に make*・xOf の境 / tri→pingPong をやめる（triWave の WhyNot と食い違う・案 triangle01） / G4 の文書 3 本（base.md ほか）と G6c の perf2d.md。問い 2（G6h）は人の決定 ② でレビューに任された物なので「入れる」と判定。

- 人の決定（12-07）: G4 の RasterExtras・noExtras を足す（engine 拡張の承認）。第 2 レビュー 84 点・G6h はレビュー判定で入れる。実装へ。
- 段 S0-S2（G0 c75a1b379・G1 98e2b9dd1・G2 535e182df・G3 次のコミット）: engine_world の make test が緑（2236 通過）。
- 段 S3-S4（G4 70d45ecad・G5 1d37dd7b9）: 画素は前後 cmp で差 0（game-starter 2D 4 枚・3D 5 枚・flow-video tape 424 コマ・GIF 2 本）。engine_tools 438・engine 1749 緑。fpkg 4e006023→8855d796 で版が変わったことを確認。
- 段 S5-S6（G6a-h）: 改名 31 名を 8 コミット。Fx.drawAll→placedItemsOfAll（review の推し）・ShaderEval は 3d を数字の後ろへ（evalMaterial3dMip）・Curve.tri→triangle01。テスト名の旧名（testEvalCompiled3* など）は直していない。engine/engine_world/engine_tools 緑。
- S7: 移行メモ・api-digest・layers（297・publicApi 13・check OK）・lint（doc-refs は flix.jar 無しの既存 11 件で落ちる・自分の旧名は 0）・game-starter 2D/3D check OK。
