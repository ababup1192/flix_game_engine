// リザルト画面で報酬加算とヒットストップを同期する。確認入力は停止中にも受け取る。
mod PresentationKitExample {
    pub def score(elapsed: Int32): Int32 =
        let frame = Plugin.HitStop.frame({first=10, spacing=10, hold=3}, 2, elapsed);
        Plugin.PresentationKit.gauge(90, 60, 100, false, frame, 30)
}
