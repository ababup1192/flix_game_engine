// Render3d.Internal — Render3d（GL の 3D の描き手）の中身を置く子のモジュールの親。外から呼ぶ関数は Render3d に残す。compute の低い層（pipeline・kernel の字）も置く。
// WhyNot: 子の関数を非 pub にしない — Flix では親（Render3d）から子の関数を呼ぶには pub が要り、パッケージの中だけで見える pub が無い。
pub mod Render3d.Internal {
}
