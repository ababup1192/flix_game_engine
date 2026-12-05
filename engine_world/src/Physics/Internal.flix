// Physics.Internal — 2D と 3D の剛体の物理が使い合う内部の道具の親。ゲームの src と test から呼ばない（lint-forbid の app-internal が止める）。
// WhyNot: 子の関数を非 pub にしない — Flix では親から子の関数を呼ぶには pub が要る。
pub mod Physics.Internal {
}
