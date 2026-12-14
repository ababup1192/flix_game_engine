// 分岐まで幹と同じ座標・乱数を使い、落雷ごとに経路を切り替える。
mod ElementalLightning {
    use fge::{Color, Mat4, Mesh3d, Num, Scene3d, Vec3}

    def noise(seed: Float64): Float64 =
        let v = Num.sin(seed * 127.1 + 31.7) * 43758.545;
        v - Float64.floor(v) - 0.5

    def point(lane: Int32, j: Int32, strike: Int32): Vec3.Vec3 =
        let u = Int32.toFloat64(j) / 18.0;
        let l = Int32.toFloat64(lane);
        let s = Int32.toFloat64(strike);
        let junction = 0.19 + 0.13 * Int32.toFloat64(Int32.modulo(lane,4));
        let branch = if (lane == 0) 0.0 else Num.clamp01((u-junction)/(1.0-junction));
        let a = 2.40*l + 0.25*noise(l+s);
        let k = (if (branch > 0.0) l else 0.0)*73.0 + s*17.0 + Int32.toFloat64(j);
        let taper = 0.21*Num.sin(3.14159*u);
        Vec3.v3(-0.25 + 0.39*u + 0.105*Num.sin(u*9.1+0.28*s) + taper*noise(k) + branch*0.86*Num.cos(a),
                0.035 + 2.1*(1.0-u) + taper*noise(k+13.0) + branch*0.09,
                0.04+0.11*Num.sin(u*9.0+s*0.33)+taper*noise(k+31.0)+branch*0.86*Num.sin(a))

    def build(strike: Int32): Mesh3d.Mesh3d =
        let faces = List.flatMap(lane -> List.flatMap(j -> {
            let p = point(lane,j,strike);
            let q = point(lane,j+1,strike);
            let face = (w, z, c) -> {
                let v = (k,side) -> Vec3.v3(k#x+side*w,k#y,k#z+z);
                {points = v(p,1.0)::v(q,1.0)::v(q,-1.0)::v(p,-1.0)::Nil, color = c}
            };
            let w = if (lane == 0) 0.023 else 0.010;
            if (lane > 0 and Int32.toFloat64(j+1)/18.0 <= 0.19+0.13*Int32.toFloat64(Int32.modulo(lane,4))) Nil
            else face(w*1.9,0.010,Color.rgb8(86,64,137)) :: face(w,0.0,Color.rgb8(164,142,255)) ::
                 face(w*0.43,-0.008,Color.rgb8(225,246,255)) :: Nil
        }, List.range(0,18)), List.range(0,9));
        let ground = List.flatMap(i -> List.map(j -> {
            let a = Int32.toFloat64(i)*2.39996;
            let s = Int32.toFloat64(strike);
            let v = (n,side) -> {
                let u = Int32.toFloat64(n)/9.0;
                let r = u*(0.68+0.60*noise(a+s));
                let theta = a+u*0.76+0.15*noise(Int32.toFloat64(n)+a+s);
                Vec3.v3(0.14+r*Num.cos(theta)+side*0.006,0.026+0.006*side,r*Num.sin(theta))
            };
            {points = v(j,-1.0)::v(j+1,-1.0)::v(j+1,1.0)::v(j,1.0)::Nil, color = Color.rgb8(152,136,196)}
        },List.range(0,9)),List.range(0,14));
        let bothSides = List.flatMap(f -> f :: {points = List.reverse(f#points) | f} :: Nil,ground);
        Mesh3d.fromPolygons(List.append(faces,bothSides))

    pub def prepare(): Float64 -> List[Scene3d.Instance3d] =
        let meshes = List.toVector(List.map(build,List.range(0,24)));
        t -> {
            let life = Num.clamp01((t-0.22)/0.22) * Num.clamp01((3.45-t)/0.74);
            let k = Float64.floor(t*6.4);
            let flicker = 1.0-0.16*(t*6.4-k);
            if (life <= 0.001) Nil
            else Scene3d.meshInstance(Vector.get(Int32.modulo(Option.getWithDefault(0,Float64.tryToInt32(k)),24),meshes),
                     Mat4.scale(Vec3.v3(life*flicker,life,life*flicker))) :: Nil
        }

    pub def instances(t: Float64): List[Scene3d.Instance3d] = prepare()(t)
}
