mod TestVfx3dDoc {
    def volume(fields: String): String =
        "{\"version\":1,\"duration\":1,\"groups\":[{\"id\":\"body\",\"layers\":["
            + "{\"id\":\"mist\",\"kind\":\"volume\",\"life\":1," + fields + "}]}]}"

    @Test
    def readsVolumeSpaceAndTimeCurves(): Unit \ Assert =
        let json = volume("\"size\":[2,3,4],\"radius\":[[0,0.1],[1,1]],\"densityByHeight\":[[0,2],[1,0]],"
            + "\"heightScale\":0.8,\"density\":3,\"emission\":[[0.25,0],[0.75,2]],\"rotation\":-2,"
            + "\"twist\":-0.5,\"frequency\":4,\"baseColor\":\"#102030\",\"hotColor\":\"#ffffff\",\"slices\":5,\"resolution\":8");
        let spec = match Vfx3dDoc.parse(json) { case Ok(s) => s case Err(e) => bug!(e) };
        let group = match spec#groups { case g :: Nil => g case _ => bug!("expected one group") };
        let layer = match group#layers { case l :: Nil => l case _ => bug!("expected one layer") };
        let v = match layer#kind { case Vfx3dDoc.Kind.Volume(value) => value case _ => bug!("expected volume") };
        Assert.assertEq(expected = (0.0,0.1) :: (1.0,1.0) :: Nil, v#radius);
        Assert.assertEq(expected = (0.0,2.0) :: (1.0,0.0) :: Nil, v#densityByHeight);
        Assert.assertEq(expected = (0.25,0.0) :: (0.75,2.0) :: Nil, v#emission);
        Assert.assertEq(expected = (5,8,-0.5,4.0), (v#slices,v#resolution,v#twist,v#frequency))

    @Test
    def rejectsInvalidVolumeBoundsAndSampling(): Unit \ Assert =
        let invalid = "\"slices\":0" :: "\"resolution\":65" :: "\"resolution\":4.5"
            :: "\"size\":[0,3,4]" :: "\"radius\":1.1" :: "\"density\":-1" :: "\"heightScale\":-1"
            :: "\"emission\":[[0.2,0],[0.1,1]]" :: "\"baseColor\":false" :: "\"frequency\":0" :: Nil;
        Assert.assertEq(expected = Nil, List.filter(fields -> match Vfx3dDoc.parse(volume(fields)) {
            case Ok(_) => true
            case Err(_) => false
        }, invalid))

    @Test
    def enforcesVolumeCellBudgetAcrossLayers(): Unit \ Assert =
        let json = volume("\"resolution\":64,\"slices\":64},{\"id\":\"haze\",\"kind\":\"volume\",\"life\":1");
        Assert.assertEq(expected = true, match Vfx3dDoc.parse(json) {
            case Err(msg) => String.contains(substr = "262144 volume cells", msg)
            case Ok(_) => false
        })

    def ribbon(extra: String): String =
        "{\"version\":1,\"duration\":2,\"groups\":[{\"id\":\"body\",\"layers\":["
            + "{\"id\":\"火柱\",\"kind\":\"ribbon\",\"start\":0.5,\"life\":1.5," + extra + "}]}]}"

    def material(alpha: String): String =
        "\"material\":{\"out\":{\"kind\":\"fill\",\"shade\":{\"kind\":\"solid\",\"color\":\"#fff080\"},\"alpha\":" + alpha + "}}"

    /// 軌道上の幅と時間による不透明度は独立した入力。寿命の終端はアセットの終端と一致できる。
    @Test
    def readsSpatialWidthAndTimeOpacity(): Unit \ Assert =
        let json = ribbon("\"width\":[[0,0.25],[1,0.5]],\"opacity\":[[0.25,1],[0.75,0]],\"segments\":256,"
            + material("{\"kind\":\"param\",\"name\":\"vfxTime\"}"));
        let spec = match Vfx3dDoc.parse(json) {
            case Ok(s) => s
            case Err(e) => bug!(e)
        };
        let group = match spec#groups { case g :: Nil => g case _ => bug!("expected one group") };
        let layer = match group#layers { case l :: Nil => l case _ => bug!("expected one layer") };
        let result = match layer#kind {
            case Vfx3dDoc.Kind.Ribbon(r) => (r#width, layer#opacity, r#segments, Option.map(ShaderDoc.paramNames, layer#material))
            case _ => bug!("expected ribbon")
        };
        Assert.assertEq(expected = ((0.0,0.25) :: (1.0,0.5) :: Nil, (0.25,1.0) :: (0.75,0.0) :: Nil, 256, Some("vfxTime" :: Nil)), result)

    /// 1点ずつ正しい型でも、時刻が重なるカーブは編集箇所のパス付きで弾く。
    @Test
    def identifiesUnorderedCurve(): Unit \ Assert =
        let msg = match Vfx3dDoc.parse(ribbon("\"opacity\":[[0.5,1],[0.5,0]]")) {
            case Err(e) => e
            case Ok(_) => bug!("accepted coincident keys")
        };
        let required = "groups[0]" :: "body" :: "layers[0]" :: "火柱" :: "opacity" :: "increasing" :: Nil;
        Assert.assertEq(expected = Nil, List.filter(s -> not String.contains(substr = s, msg), required))

    /// 分割数は整数、幅は非負、カーブの横軸は0..1。その種類で意味の無い欄も弾く。
    @Test
    def rejectsMalformedLayerFields(): Unit \ Assert =
        let invalid = "\"segments\":0" :: "\"segments\":257" :: "\"segments\":2.5"
            :: "\"width\":[[-0.1,1]]" :: "\"width\":[[0,-1]]" :: "\"width\":[]"
            :: "\"opacity\":1.1" :: "\"blend\":\"add\"" :: "\"path\":{\"offset\":[0,0,0]}"
            :: "\"color\":[[0,\"#ffffff\"],[1,\"bad-color\"]]" :: "\"count\":1"
            :: material("{\"kind\":\"param\",\"name\":\"level\"}")
            :: material("{\"kind\":\"tex\",\"name\":\"missing.png\"}")
            :: material("{\"kind\":\"pow\",\"p\":1,\"of\":{\"kind\":\"time\",\"scale\":1,\"offset\":{\"kind\":\"const\",\"value\":0}}}")
            :: Nil;
        let accepted = List.filter(fields -> match Vfx3dDoc.parse(ribbon(fields)) {
            case Ok(_) => true
            case Err(_) => false
        }, invalid);
        Assert.assertEq(expected = Nil, accepted)
}
