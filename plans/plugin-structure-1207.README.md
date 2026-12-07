# プラグイン構造のメモ（2026-12-07 まとめ）

## 人の決め（時系列）
- 12-04: game-starter の見本を `src/sample/` に集める（starter-sample-folder 第 2 版・軽い形）。将来は Bevy の Plugin 型の受け口と `fge add <機能>`（shadcn のように写して 1 行足す）へ育てる。自作の部品も add できるといい。
- 12-04: 新しいゲームの出発点を「骨組み＋差し込める部品」にし、ジャンルのテンプレートを engine から外す（engine-skeleton-recipes）。
- 12-05: 1 フォルダ化は main 入り。試しは 21.5 手 → 12.2 手（57%）で区切った。「小さい 3D と 2D のスターターにアドオンで機能を増やしていくのがこれからの流儀」。
- 12-06: engine は「プラグインだけ」にする。templates/ は 2D と 3D のスターター以外を別リポジトリ（flix_game_engine_examples）へ。ノベルもプラグインで今の機能がそろったら外す。名前は Plugin に統一し、`plugins/` に置く。受け口は templates-out の段 7。
- 12-06: 「関数型なので依存管理が楽・継承の管理が要らない」「Bevy は参考にしつつ、effect や Flix の強みを活かす」。Plugin の形は Bevy から借り、実行時の仕組みは effect・row・純粋な関数・型で置き換える。部品どうしの書き込みは、命令を値で返す案（novel-tape-plugins、plugin-row-contract）。

## 進み具合（12-07）
- templates-out の段 1〜3a は main 入り。2D の game-starter と 3D の game-starter-3d ができた。
- プラグインの受け口（段 7）とノベル・テープのプラグインは計画だけで、まだ作っていない。

## ファイル
| ファイル | 中身 |
|---|---|
| plans/templates-out.md（+ review・notes・stage*.notes） | テンプレートを外してスターター 2 本＋プラグインにする計画。13 行の決めは了承済み |
| plans/novel-tape-plugins.md（+ review1〜3・notes） | ノベルとテープをプラグインにする設計（effect・row・命令を値で返す形） |
| plans/plugin-row-contract.md（+ review1〜2） | プラグインの受け口の型（row）の約束 |
| plans/engine-skeleton-recipes.md（+ review1〜3・notes） | 骨組み＋部品の計画（元の案） |
| plans/starter-sample-folder.md（+ v1・v2・review・notes） | 見本を 1 フォルダへ。v1 は Plugin の record 案（退けた版） |
| plans/starter-trim.md（+ notes） | スターターの削り |
| plans/showcase-samples.md | 見本の並べ方 |
