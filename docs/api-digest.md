<!-- engine v0.151.0 / 生成: 2026-12-26 -->
<!-- 生成物: bin/fge api-digest が作る。手で編集しない（make api-digest で作り直す） -->

# API ダイジェスト

engine / engine_world / engine_tools / engine_full が公開している `pub def` / `pub enum` /
`pub type alias` の一覧。**API の型・引数を調べる時は、ソースを grep する前に
まずここを読む。** 実装や WhyNot コメントまでは載っていないので、シグネチャだけで
足りないときにだけ元ファイルを開く。

パッケージごとに分けている（1 ファイルが大きくなりすぎると、それ自体を読むのが
grep 代わりの重い作業になってしまうため）。調べたいモジュールがどのパッケージに
あるか分からないときは `make module Q=<やりたいこと>`（目次は [module-index.md](module-index.md)）を先に引く。
| パッケージ | モジュール数 | 宣言数 | ファイル |
|---|---|---|---|
| engine | 121 | 1691 | [api-digest/engine.md](api-digest/engine.md) |
| engine_world | 165 | 2110 | [api-digest/engine_world.md](api-digest/engine_world.md) |
| engine_tools | 28 | 232 | [api-digest/engine_tools.md](api-digest/engine_tools.md) |
| engine_full | 11 | 63 | [api-digest/engine_full.md](api-digest/engine_full.md) |
