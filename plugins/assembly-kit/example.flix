// preview に部品と表示状態を渡し、返ったシーンを Render.scene3d で描きます。
mod AssemblyKitExample {
    use Plugin.AssemblyKit
    use fge::{Scene3d, Render}

    pub def preview(state: AssemblyKit.State, parts: List[AssemblyKit.Part], angle: Float64): Option[Scene3d.Scene3dCmd] =
        let area = AssemblyKit.layout({ x = 480.0, y = 300.0 }, state)#preview;
        AssemblyKit.prepare(state, parts) |> Option.flatMap(p ->
            AssemblyKit.scene(p, { x = 480.0, y = 300.0 }, area, { yaw = angle, pitch = 0.52, fovY = 0.56 }))

    pub def massGauge(grams: Float64): List[Render.PlacedItem] =
        AssemblyKit.gauge({ x = 12.0, y = 270.0, width = 100.0, height = 3.0 },
            { value = grams, baseline = 120.0, lower = 0.0, upper = 200.0, preferLow = true }, AssemblyKit.style(), 1)
}
