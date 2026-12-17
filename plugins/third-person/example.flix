// World で ThirdPerson.stateAt(feet, yaw) を保存し、毎フレーム advance に渡す。
// 3Dスターターでは world は res#level#world。yaw は視点の角度（rad）、jump は押した瞬間。
// SceneView では camera に v#level#boxes と視点の角度を渡す。描画の位置は state#body#feet、向きは state#heading。
mod ThirdPersonExample {
    use Plugin.{ThirdPerson, FollowCamera}
    use fge::{Camera3d, CollisionShape3d, CollisionWorld3d, Vec3}

    pub def advance(world: CollisionWorld3d.CollisionWorld3d, input: ThirdPerson.Input, dt: Float64, state: ThirdPerson.State): ThirdPerson.State =
        ThirdPerson.step(world, ThirdPerson.settings(), input, dt, state)

    pub def camera(boxes: List[CollisionShape3d.Box3d], state: ThirdPerson.State, yaw: Float64, pitch: Float64): Camera3d.Camera3d =
        let p = state#body#feet;
        FollowCamera.follow(boxes, Vec3.v3(p#x, p#y + 1.2, p#z), yaw, pitch, 4.0, 0.9)
}
