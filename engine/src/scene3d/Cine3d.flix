/// 秒を指定して再生・シークできるカメラと、2 点間を結ぶローカル +Z 軸の配置。
pub mod Cine3d {
    pub type alias Pose = { eye = Vec3.Vec3, focus = Vec3.Vec3, fov = Float64, roll = Float64 }

    pub def ease(a: Float64, b: Float64, t: Float64): Float64 =
        let k = if (b <= a) (if (t < a) 0.0 else 1.0) else Num.clamp(0.0,1.0,(t-a)/(b-a));
        k*k*(3.0-2.0*k)

    pub def mix(a: Vec3.Vec3, b: Vec3.Vec3, k: Float64): Vec3.Vec3 =
        Vec3.add(a,Vec3.mul(Vec3.sub(b,a),k))

    pub def blend(a: Pose, b: Pose, k: Float64): Pose =
        let u = Num.clamp(0.0,1.0,k);
        let delta = b#roll - a#roll;
        { eye = mix(a#eye,b#eye,u), focus = mix(a#focus,b#focus,u),
          fov = a#fov + (b#fov - a#fov)*u, roll = a#roll + Num.atan2(Num.sin(delta),Num.cos(delta))*u }

    def angles(d: Vec3.Vec3): (Float64, Float64) =
        let h = Num.sqrt(d#x*d#x + d#z*d#z);
        (if (h < 1.0e-10) 0.0 else Num.atan2(d#x,d#z),Num.atan2(0.0-d#y,h))

    /// 振幅はラジアン。衝撃の前と終了後は必ず 0。
    pub def impulse(elapsed: Float64, duration: Float64, amount: Float64): Float64 =
        if (duration <= 0.0 or elapsed < 0.0 or elapsed >= duration) 0.0 else {
            let k = 1.0-elapsed/duration;
            amount*k*k*(0.65*Num.sin(72.0*elapsed)+0.35*Num.sin(109.0*elapsed))
        }

    pub def camera(p: Pose, shake: Float64): Camera3d.Camera3d =
        let (yaw,pitch) = angles(Vec3.sub(p#focus,p#eye));
        { roll = p#roll + shake*0.45 | Camera3d.camera(p#eye,yaw+shake*0.38,pitch+shake,Num.clamp(0.01,3.13,p#fov)) }

    /// 単位長の形の始点を a、終点を b に置く。太さは X と Y に等しく掛ける。
    pub def span(a: Vec3.Vec3, b: Vec3.Vec3, width: Float64): Mat4.Mat4 =
        let d = Vec3.sub(b,a);
        let (yaw,pitch) = angles(d);
        Mat4.trs(a,Vec3.v3(pitch,yaw,0.0),Vec3.v3(width,width,Vec3.length(d)))
}
