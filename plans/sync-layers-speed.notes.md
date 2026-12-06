# sync-layers の高速化 引き継ぎメモ

- 前: make sync-layers 毎回 約 6〜10 s（rm -rf して link-tree.sh で 1,184 本を張り直す）。
- 後: 変わっていない時 約 0.6〜0.8 s。bin/sync-layer.sh が「あるべき一覧」と「今の symlink（stat -f %N %Y）」を比べ、差だけ消す・張る。
- 確かめ: 前後の symlink 一覧が同一（新しい worktree・.layers 無しからも）。足す・消す・動かす（test のフォルダ移動）も一覧が正しく、戻すと元に戻る。
- gl-jar の前提は 0.44 s で、改める所は無い。
- テスト: engine_tools 7.6 s（438 緑）・engine_world 12.9 s（2162 緑）・render_gl 38.5 s（1276 緑）。
- link-tree.sh は触っていない（他の target はそのまま）。
