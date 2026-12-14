mod Scenery {
    use fge::{Scene3d}

    /// Level.build で一度作る。SceneView が毎フレーム左から適用する。
    /// 動きは scene#time（秒）で決め、既存の物は残す。複数なら a :: b :: Nil。
    pub def build(): List[Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd] = Nil
}
