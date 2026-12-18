// 足元の座標を PlatformerBody.init に渡して開始。16px タイルで床の行番号と経過秒を毎フレーム渡す。
mod PlatformerBodyExample {
    use Plugin.PlatformerBody

    pub def step(body: PlatformerBody.Body, input: PlatformerBody.Input, floorRow: Int32, dt: Float64): PlatformerBody.Body =
        PlatformerBody.step(PlatformerBody.defaults(), c -> c#y >= floorRow,
            _ -> false, 16.0, input, dt, body)
}
