/// WebGPU の波に重ねる高さ。世界 XZ を texture の左端の領域へ写す。
pub mod Scene3d.WaveGrid {
    use ShaderDoc.{Field, FilterMode, TexChan}

    pub type alias Grid = { name = String, origin = Vec2.Vec2, size = Vec2.Vec2, width = Float64 }

    // WhyNot: 材質の params は頂点プログラムの鍵に含まれない。座標変換も Spec に置く。
    pub def withGrid(g: Grid, spec: ShaderDoc.Spec): ShaderDoc.Spec =
        if (not (g#size#x > 0.0 and g#size#y > 0.0 and g#width > 0.0 and g#width <= 1.0)) spec else {
            let tex = Field.Sampler({filter=FilterMode.Linear,of=Field.Tex({name=g#name,chan=TexChan.R})});
            {bindings = ("r3dWaveHeight",tex) :: ("r3dWaveX",Field.Const(g#origin#x)) :: ("r3dWaveZ",Field.Const(g#origin#y)) ::
                ("r3dWaveWidth",Field.Const(g#size#x)) :: ("r3dWaveLength",Field.Const(g#size#y)) ::
                ("r3dWaveTile",Field.Const(g#width)) :: spec#bindings | spec}
        }

    pub def gridOf(spec: ShaderDoc.Spec): Option[Grid] = match spec#bindings {
        case ("r3dWaveHeight",Field.Sampler({filter=FilterMode.Linear,of=Field.Tex({name=name,chan=TexChan.R})})) ::
             ("r3dWaveX",Field.Const(x)) :: ("r3dWaveZ",Field.Const(z)) ::
             ("r3dWaveWidth",Field.Const(w)) :: ("r3dWaveLength",Field.Const(h)) ::
             ("r3dWaveTile",Field.Const(tile)) :: _ =>
            Some({name=name,origin=Vec2.v2(x,z),size=Vec2.v2(w,h),width=tile})
        case _ => None
    }
}
