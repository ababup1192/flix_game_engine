mod Game {
    // 毎コマ通る View。
    def frame(t: Int32): Int32 = smooth(t) + Scene3d.withParams(t, 1) + Scene3d.material(t) + Scene3d.staticGroup(t)

    // 値で受け取るだけ（正しい形）。
    def tail(t: Int32): Int32 = Mesh3d.contentHash(t)

    def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t)

    // 読み込みで 1 回だけ作る（View から届かない）。
    def load(): Int32 = Scene3d.staticGroup(1) + Mesh3d.fromArrays(2)

    def hud(t: Int32): Int32 = tail(t)

    def app(): (Int32 -> Int32, Int32 -> Int32, Int32) =
        (Resources.view(frame), Resources.view(hud), load())

    def lambdaApp(): Int32 -> Int32 =
        Resources.view(t -> Mesh3d.fromArrays(t))

    def main(): Unit \ IO = {
        let (_, _, _) = app();
        discard lambdaApp();
        ()
    }
}
