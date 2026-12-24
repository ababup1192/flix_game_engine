// World に AimPick.noFocus() を 1 つ持ち、毎フレーム next に通す。カメラは画面を描く物と同じ値を渡す。
mod AimPickExample {
    use Plugin.AimPick
    use fge::{Camera3d, CollisionShape3d}

    /// walls = 選べない壁や床の箱・things = 選べる物の id と箱。
    pub def next(dt: Float64, camera: Camera3d.Camera3d, reach: Float64, walls: List[CollisionShape3d.Box3d], things: List[(a, CollisionShape3d.Box3d)], focus: AimPick.Focus[a]): AimPick.Focus[a] with Eq[a] =
        let targets = things |> List.map(p -> { id = fst(p), box = snd(p), reach = AimPick.within(reach) });
        AimPick.step(AimPick.settings(), dt, Camera3d.forwardRay(camera), walls, targets, focus)
}
