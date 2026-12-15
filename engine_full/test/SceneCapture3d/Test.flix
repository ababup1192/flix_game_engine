mod SceneCapture3d.Test {
    /// +Z は左右の継ぎ目、−Z は中央。上下の面も画像の上下と対応する。
    @Test
    def testPanoramaAxes(): Unit \ Assert =
        let faces = Vector.range(0,6) |> Vector.map(i -> {
            let q = Num.pi()*0.5;
            let camera = Camera3d.camera(Vec3.zero(), if (i<4) Int32.toFloat64(i)*q else 0.0,
                if (i==4) -q else if (i==5) q else 0.0,q);
            {data=Vector.range(0,16) |> Vector.map(_ -> i-16777216), right=Camera3d.right(camera),
             up=Camera3d.up(camera),forward=Camera3d.forward(camera)}
        });
        let axes = match SceneCapture3d.panorama(4,faces) {
            case Err(_) => Nil
            case Ok(tex) => match Texture3d.sourceOf(tex) {
                case Texture3d.Source.Argb(pixels) =>
                    List.map(i -> Vector.get(i,pixels)+16777216,List#{64,68,72,76,79,8,120})
                case _ => Nil
            }
        };
        Assert.assertEq(expected=List#{0,3,2,1,0,4,5},axes)
}
