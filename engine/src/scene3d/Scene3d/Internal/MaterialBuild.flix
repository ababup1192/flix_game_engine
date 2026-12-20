// Scene3d.Internal.MaterialBuild — 材質の値から導く欄（shaderHash・texReads）と metallicRoughness・AO の Param・色の場の組み立て。Scene3d の with… の中身。

pub mod Scene3d.Internal.MaterialBuild {
    use Scene3d.{Material3d, MaterialData, MaterialFields, MetallicRoughness, Occlusion, material}

    /// r の spec・emission・metallicRoughnessShade から導く欄（shaderHash・texReads）を、初めて読まれた時に求める形で作り直す。
    /// 木（この 3 つ）を新しく作る口が通す。spec の名前だけを替える withSpecName は withShaderHash を通り、木の変わらない withoutEmission・withoutMetallicRoughness は通らない。
    // WhyNot: 作る時にすぐ求めない — View で毎コマ材質を組み直すゲームでは、CPU の描き出しのように鍵を読まない描き手でも払うことになる。
    // WhyNot: 鍵のための lock の表（memo）を置かない — Flix の Lazy は force を lock で守って 1 回だけ求め、鍵は材質の値が持つので、
    //   別のスレッドから材質を読んでも表の取り合いが起きない。
    // WhyNot: 絵の組を描き手の側の shaderHash の表に控えない — shaderHash は絵の名前を比べない鍵で、同じ木で別の絵を貼る材質が同じ鍵になる。
    pub def withShaderKeys(r: MaterialFields): MaterialFields =
        let (spec, emission, metallicRoughness, bump) = (r#spec, r#emission, r#metallicRoughnessShade, r#bumpField);
        let bumpFieldOpt = Option.map(b -> b#height, bump);
        { shaderHash = lazy HashCollisionTest.maskHash(ShaderDoc.Internal.SpecKey.hashMaterialWithBump(spec, emission, metallicRoughness, bump)),
          texReads = lazy ShaderDoc.materialTexReadsWithBump(spec, emission, metallicRoughness, bumpFieldOpt),
          seesThrough = lazy ShaderDoc.readsOpaqueCopy(spec, emission, metallicRoughness),
          readsOffset = lazy ShaderDoc.readsPositionOffset(spec, emission, metallicRoughness) | r }

    /// withShaderKeys の、shaderHash だけを作り直す版（spec の名前だけを替えた時。texReads・seesThrough・readsOffset は名前を読まないので前の Lazy のまま）。
    def withShaderHash(r: MaterialFields): MaterialFields =
        let (spec, emission, metallicRoughness, bump) = (r#spec, r#emission, r#metallicRoughnessShade, r#bumpField);
        { shaderHash = lazy HashCollisionTest.maskHash(ShaderDoc.Internal.SpecKey.hashMaterialWithBump(spec, emission, metallicRoughness, bump)) | r }

    def withMetallicRoughnessOf(mr: MetallicRoughness, r: MaterialFields): Material3d =
        let shade = metallicRoughnessShadeOf(mr#texture, r#occlusion);
        let params = withPbrParams(Some(mr), r#occlusion, r#params);
        MaterialData.MaterialData(withShaderKeys({ metallicRoughness = Some(mr), metallicRoughnessShade = Some(shade), params = params | r }))

    def pbrParamMetallic(): String = "pbr:metallic"
    def pbrParamRoughness(): String = "pbr:roughness"
    def pbrParamOcclusion(): String = "pbr:occlusion"

    def withOcclusionParam(o: Option[Occlusion], params: Map[String, Float64]): Map[String, Float64] = match o {
        case None    => params
        case Some(v) => putParam(pbrParamOcclusion(), v#strength, params)
    }

    /// 0..1 に丸める（NaN は 0）。
    pub def unitOf(x: Float64): Float64 = if (Float64.isNan(x)) 0.0 else Float64.max(0.0, Float64.min(1.0, x))

    /// r = metallic・g = roughness・b = AO の色。形は絵の名前だけで決まる（値は Param なので、値を替えても GLSL は同じ）。
    /// b は occlusion があれば 1 − strength × (1 − 絵の R)・無ければ Const 0（描き手は hasMaterialOcclusion が偽なら b を読まない）。
    // WhyNot: 値を Const で書かない — Const は GLSL の字に入り、値ごとに別のプログラムを組む（球を粗さで 10 個並べると 10 本）。
    // WhyNot: AO を別の Shade の欄にしない — 欄を足すと材質を比べる所（eqMaterial・hashMaterial・limitMaterialTexReads・batch の鍵）を全部増やすことになる。
    //   ARM の絵は名前が同じなので、ShaderDoc.materialTexReads が 1 組にまとめる。
    def metallicRoughnessShadeOf(texture: Option[String], occlusion: Option[Occlusion]): ShaderDoc.Shade =
        let factor = (name: String) -> ShaderDoc.Field.Param({ name = name });
        let read = (name: String, chan: ShaderDoc.TexChan) -> match texture {
            case None    => factor(name)
            case Some(t) =>
                ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = factor(name),
                                      b = ShaderDoc.Field.Sampler({ filter = ShaderDoc.FilterMode.Linear,
                                                                   of = ShaderDoc.Field.Tex({ name = t, chan = chan }) }) })
        };
        let one = ShaderDoc.Field.Const(1.0);
        let ao = match occlusion {
            case None    => ShaderDoc.Field.Const(0.0)
            case Some(o) =>
                let red = ShaderDoc.Field.Sampler({ filter = ShaderDoc.FilterMode.Linear, of = ShaderDoc.Field.Tex({ name = o#texture, chan = ShaderDoc.TexChan.R }) });
                ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Sub, a = one,
                                      b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = factor(pbrParamOcclusion()),
                                                                b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Sub, a = one, b = red }) }) })
        };
        ShaderDoc.Shade.Rgb({ r = read(pbrParamMetallic(), ShaderDoc.TexChan.B), g = read(pbrParamRoughness(), ShaderDoc.TexChan.G), b = ao })

    /// 既存の材質を保ったままシェーダーに渡す値を更新する。
    pub def putParam(key: String, value: Float64, params: Map[String, Float64]): Map[String, Float64] =
        Map.insert(key, value, params)

    /// 追加のパラメータと PBR の値を合成する。カスタムシェーダーのときは AO の強さも挿入しない。
    pub def withPbrParams(mr: Option[MetallicRoughness], ao: Option[Occlusion], params: Map[String, Float64]): Map[String, Float64] = match mr {
        case None    => params
        case Some(v) => withOcclusionParam(ao, putParam(pbrParamRoughness(), v#roughness, putParam(pbrParamMetallic(), v#metallic, params)))
    }

    def withoutPbrParams(params: Map[String, Float64]): Map[String, Float64] =
        Map.remove(pbrParamOcclusion(), Map.remove(pbrParamRoughness(), Map.remove(pbrParamMetallic(), params)))

    pub def solidMaterial(color: Color): Material3d =
        material({ name = "scene3d:solid", cycleRate = 0.0, bindings = Nil,
                   out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(color), alpha = ShaderDoc.Field.Const(1.0) }) })

    pub def texturedMaterial(texture: String, filter: ShaderDoc.FilterMode): Material3d =
        let read = (chan: ShaderDoc.TexChan) -> ShaderDoc.Field.Sampler({ filter = filter, of = ShaderDoc.Field.Tex({ name = texture, chan = chan }) });
        let tinted = (chan: ShaderDoc.TexChan) ->
            ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = read(chan), b = ShaderDoc.Field.VertexColor({ chan = chan }) });
        material({ name = "scene3d:textured:${ToString.toString(filter)}", cycleRate = 0.0, bindings = Nil,
                   out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = tinted(ShaderDoc.TexChan.R), g = tinted(ShaderDoc.TexChan.G),
                                                                            b = tinted(ShaderDoc.TexChan.B) }),
                                              alpha = read(ShaderDoc.TexChan.A) }) })

    pub def withMetallicRoughness(metallic: Float64, roughness: Float64, m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        let texture = r#metallicRoughness |> Option.flatMap(mr -> mr#texture);
        withMetallicRoughnessOf({ metallic = unitOf(metallic), roughness = unitOf(roughness), texture = texture }, r)

    pub def withMetallicRoughnessTexture(texture: String, m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        let (metallic, roughness) = r#metallicRoughness |> Option.map(mr -> (mr#metallic, mr#roughness)) |> Option.getWithDefault((1.0, 1.0));
        withMetallicRoughnessOf({ metallic = metallic, roughness = roughness, texture = Some(texture) }, r)

    pub def withMetallicRoughnessShade(shade: ShaderDoc.Shade, m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        MaterialData.MaterialData(withShaderKeys({ metallicRoughness = None, metallicRoughnessShade = Some(shade), params = withoutPbrParams(r#params) | r }))

    pub def withoutMetallicRoughness(m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        let without = { metallicRoughness = None, metallicRoughnessShade = None, params = withoutPbrParams(r#params) | r };
        // WhyNot: 色の場の無い材質で Lazy を作り直さない — 木が変わらないので、前の値が読んだ鍵と絵の組をそのまま使える。
        MaterialData.MaterialData(if (Option.isEmpty(r#metallicRoughnessShade)) without else withShaderKeys(without))

    pub def withOcclusionTexture(texture: String, strength: Float64, m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        let withAo = { occlusion = Some({ texture = texture, strength = unitOf(strength) }) | r };
        match r#metallicRoughness {
            case Some(mr) => withMetallicRoughnessOf(mr, withAo)
            case None     => MaterialData.MaterialData(withAo)
        }

    pub def withEmission(s: ShaderDoc.Shade, m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        MaterialData.MaterialData(withShaderKeys({ emission = Some(s) | r }))

    pub def withoutEmission(m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        let without = { emission = None, emissionIntensity = 1.0 | r };
        // WhyNot: emission の無い材質で Lazy を作り直さない — 木が変わらないので、前の値が読んだ鍵と絵の組をそのまま使える。
        MaterialData.MaterialData(if (Option.isEmpty(r#emission)) without else withShaderKeys(without))

    pub def withSpecName(name: String, m: Material3d): Material3d =
        let MaterialData.MaterialData(r) = m;
        if (name == r#spec#name) m
        else MaterialData.MaterialData(withShaderHash({ spec = { name = name | r#spec } | r }))
}
