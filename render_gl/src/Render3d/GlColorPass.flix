mod Render3d.GlColorPass {
    use Render3d.{MaterialPass}
    use Render3d.GlRenderer.{PassContext, bindOpaqueCopy, carriedListsOf, drawBillboards, drawCarriedRows}
    use Render3d.GlState.{State}
    import fge.gl.GlContext
    import fge.gl.GlConst
    use Render3d.GlRows.SceneInputs
    use Render3d.SceneList.{CarriedPart, SceneList, firstBillboardRowOf, firstBlendedRowOf}

    /// 色の pass の行を、写しを読む行がある時は写しの前後に分けて描く。順: 持ち越した行（写しの前）→ 不透明の行（写しを読まない物）→ ビルボード →
    /// [映り込みだけの行があれば 写し 1 → 持ち越した行 → 不透明の行（映り込みだけの物。写しの前に環境マップ版で描いた物を描き直す）] → デカールの板 →
    /// 写し 2 → 持ち越した行 → 不透明の行（奥が透ける物）→ 残りの半透明の行。写しを読む行が無い場面は、持ち越した行 → 不透明の行 → ビルボード → 半透明の行のまま。
    // WhyNot: 写しの後の持ち越した行を場面の行の後に回さない — 持ち越した行は不透明で深度を書くので、描く順は絵に効かない。写しの前後の分け目だけ守る。
    pub def drawColorRows(gl: GlContext, state: State, gen: Int64, ctx: PassContext, ready: Render3d.GlRows.PassPrograms, inputs: SceneInputs, list: SceneList): Unit \ IO =
        let camera = ctx#camera;
        let carriedLists = carriedListsOf(inputs);
        let readsCopy = Render3d.SceneList.hasCopyRowsWith(list, carriedLists);
        let opaque = (first: Int32, end: Int32) -> Render3d.GlRows.drawRowsSpan(gl, state, gen, camera, MaterialPass.Color, ctx#eye, ctx#source, ready, ctx#held, inputs, list, first, end);
        let blended = (first: Int32, end: Int32) -> Render3d.GlRows.drawBlendedSpan(gl, state, gen, camera, ctx#eye, ctx#source, ready, ctx#held, inputs, list, first, end);
        let (fc, fl, fb, afterDecals) = (Render3d.SceneList.firstCopyRowOf(list), Render3d.SceneList.firstLateCopyRowOf(list), firstBillboardRowOf(list), Render3d.SceneList.firstAfterDecalRowOf(list));
        if (readsCopy) Render3d.GlOpaqueCopy.bind(gl, Render3d.GlOpaqueCopy.emptyCopyOf(gl, state#screenPasses#emptyCopy)) else ();
        drawCarriedRows(gl, state, gen, ctx, MaterialPass.Color, ready, inputs, CarriedPart.BeforeCopy);
        opaque(0, fc);
        drawBillboards(gl, state, ctx#billboard, camera, ctx#scene, list);
        if (Render3d.SceneList.hasEarlyCopyRowsWith(list, carriedLists)) {
            bindOpaqueCopy(gl, state, ctx, Render3d.SceneList.needsEarlyCopyWith(list, carriedLists), true);
            // 環境マップ版が同じ深度を書いてある。
            gl.depthFunc(GlConst.LEQUAL);
            drawCarriedRows(gl, state, gen, ctx, MaterialPass.Color, ready, inputs, CarriedPart.EarlyCopy);
            opaque(fc, fl);
            gl.depthFunc(GlConst.LESS)
        } else ();
        blended(firstBlendedRowOf(list), afterDecals);
        if (readsCopy) bindOpaqueCopy(gl, state, ctx, Render3d.SceneList.needsLateCopyWith(list, carriedLists), Render3d.SceneList.tracesLateCopyWith(list, carriedLists)) else ();
        drawCarriedRows(gl, state, gen, ctx, MaterialPass.Color, ready, inputs, CarriedPart.LateCopy);
        opaque(fl, fb);
        if (not Render3d.GlVolumes.hasGlVolumes(ctx#scene#rayVolumes)) () else ctx#copy |> Option.forEach(c ->
            Render3d.GlOpaqueCopy.depthForVolumes(gl, state, c#source, c#rect, c#scissor, c#msaa)
                |> Option.forEach(depth -> Render3d.GlVolumes.draw(gl, state, ctx#scene, c#rect, c#scissor, c#source, depth)));
        blended(afterDecals, Render3d.SceneList.rowCountOf(list));
        if (readsCopy) Render3d.GlOpaqueCopy.bind(gl, 0) else ()
}
