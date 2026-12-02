// RenderCache.Internal — RenderCache の中身（鍵に入れる指紋の作り方）を置く子のモジュールの親。ゲーム向けの関数は全部 RenderCache に残す。
// WhyNot: 子の関数を非 pub にしない — Flix では親（RenderCache）から子の関数を呼ぶには pub が要り、パッケージの中だけで見える pub が無い。
pub mod RenderCache.Internal {
}
