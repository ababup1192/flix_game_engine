// 背景を切り替える時に呼ぶ。Ok の状態を保存し、描画時は Backdrop.view と frameOf を使う。
mod BackdropExample {
    use Plugin.Backdrop
    use fge::{Clock}

    pub def change(now: Clock.Time[c], cfg: Backdrop.Config, name: String, state: Backdrop.State[c]): Result[String, Backdrop.State[c]] =
        Backdrop.cue(cfg, name, None, None) |> Result.map(cue -> Backdrop.apply(now, cue, state))
}
