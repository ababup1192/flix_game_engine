// 索引の見本を作るための engine の代役。名前は engine と同じ（Resources.view・Scene3d.staticGroup）。
mod Resources {
    pub def view(f: Int32 -> Int32): Int32 -> Int32 = f
}

mod Scene3d {
    pub def staticGroup(n: Int32): Int32 = n
}
