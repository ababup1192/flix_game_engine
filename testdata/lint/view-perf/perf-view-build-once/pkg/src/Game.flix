mod Game {
    // 毎コマ通る View が、別の def に集まりを作らせている（呼び出しを辿って届く）。
    def frame(t: Int32): Int32 = furniture(t) + t

    def furniture(n: Int32): Int32 = Scene3d.staticGroup(n)

    def app(): Int32 -> Int32 = Resources.view(frame)

    def main(): Unit \ IO = {
        discard app();
        ()
    }
}
