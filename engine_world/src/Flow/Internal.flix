// Flow.Internal — flow の実行器の中身（World に依らない様子・walk の 1 フレームの決め）を置く子のモジュールの親。
// ゲームが呼ぶ関数は全部 Flow に残し、ここの子はゲームの src と test から呼ばない。
// WhyNot: 子の関数を非 pub にしない — Flix では親（Flow）から子の関数を呼ぶには pub が要り、パッケージの中だけで見える pub が無い。
pub mod Flow.Internal {
}
