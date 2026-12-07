# json-read 引き継ぎメモ
- 計画段 完了: plans/json-read.md。実際に寄せるのは約 36 本・約 125 行（dup.md の 56 本・244 行は名前だけで拾った数で別物が混ざる）。
- 推し A: engine/src/core/JsonCodec.flix を同名の mod として足し、JsonCodec の読み取り 9 本を移す（外のゲームの約 900 回の呼びは無変更）。足す口 11 本・正味 約 −60 行・6〜7 h。段 0 の spike で同名 mod 2 パッケージ分割が通るか要確認（通らなければ B: JsonRead + 委譲）。
- 未確認（java を回せないため）: Gltf.intOf の BigDecimal 経路と expectInt の差・Baked.intOf の round・std FromJson の文。refactor は --cached のみ 約 45 回・.flix への grep は 1 回（hook に止められた）。
- 第 1 レビュー 66 点（plans/json-read.review1.md）: 置き場は案 C（JsonCodec.flix を丸ごと core へ・全部 pure）を推す。A の前例は誤り（engine_web は差し替え）。reqKey 49 回の行き先が無い。tryToInt32 は Float64・BigDecimal とも切り捨てで Gltf は値が変わらず問い 3 は不要・Baked は 0。DocJson 系 4 Doc と post.json: の前置きの文が変わる点を §5 へ。
- 第 2 版: レビュー 66 点を反映。置き場を案 C（JsonCodec 丸ごと core・layers.json 0 行・use の直し不要）へ。足す口 8 本（reqKey は requireKey へ）・正味 約 −40 行・問い 3 つ（C・文の英語化・requireInt の切り捨て）。Gltf.intOf の問いは外した。
- 未確認: floatToBd の unsafe IO が base の L3 に当たらないか（段 0）・root の symlink と engine_full の集め方。

- 人の決定（12-07）: ① 案 C（JsonCodec を丸ごと engine/core へ・mod 名は不変）② エラー文は英語にそろえる ③ requireInt の小数切り捨ては今のまま守り、doc の「小数は None」の誤りだけ直す。第 2 レビューが 80 点以上なら実装へ。
- 第 2 レビュー 82 点（plans/json-read.review2.md）: 第 1 の 5 点は全部直った。案 C は layers の検査上 0 行で通る（hasIO は頭だけ・規則ごとの空振り判定）。必ず直す: check-api-index が engine/src の mod を docs/modules/engine.md に要る・作り直しは make api-digest（make module は引く口）・requireVec2 [x,y] が同じ mod の decodeVec2 {x,y} と食い違う（DocJson へ推し）・段 0 で make sync（engine_full）・問い 3 は外す。
- 段 0 完了（worktree agent-a31f6a1408800e7d7）: git mv・make sync・layers OK（0 行）・api-digest 作り直し済み・engine.md/data.md に行。check-docs-sync api-index は PxSprite.drawQuadTurned（sprite.md）で既に赤＝JsonCodec と無関係。
- 段 1 完了: JsonCodec に expectArray+require* 7 本（requireVec2 は DocJson へ・段 3）・TestJsonCodec 11 本足し engine_world green。'at hit.player[0]: ...' の形の固定は HitDoc 付け替え後の TestHit（段 3）で行う。
- 段 2 完了 (dc1744d21): ExprJson 4 本・ShaderJson 5 本・Gltf 3 本・Baked numberOf を付け替え。engine/engine_world test green。retro3d classroom の旧新 PNG 比較は cmp 結果を最終報告へ。
- 段 3 完了: DocJson 3 本→require*・requireVec2Pair を DocJson へ・PostStack numOr/boolOr 英語化(post.json: 前置き維持)・TestHit に 'at hit.player[0]: 'r' is required' 固定。engine_world green。classroom の glb 描き出しは旧新 cmp 一致。
