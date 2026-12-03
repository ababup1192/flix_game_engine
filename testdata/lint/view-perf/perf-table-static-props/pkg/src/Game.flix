mod Game {
    // 毎コマ通る View の中で、動かない飾りの集まりを作っている。
    def frame(t: Int32): Int32 = Scene3d.staticGroup(200) + t

    def app(): Int32 -> Int32 = Resources.view(frame)

    def main(): Unit \ IO = {
        discard app();
        ()
    }
}
