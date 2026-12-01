// 索引の見本を作るための engine の代役。名前は engine と同じ（Resources.view・Scene3d.staticGroup など）。
mod Resources {
    pub def view(f: Int32 -> Int32): Int32 -> Int32 = f
}

mod Scene3d {
    pub def staticGroup(n: Int32): Int32 = n
    pub def material(n: Int32): Int32 = n
    pub def withParams(k: Int32, m: Int32): Int32 = k + m
}

mod Mesh3d {
    pub def fromArrays(n: Int32): Int32 = n
    pub def contentHash(m: Int32): Int32 = m
}
