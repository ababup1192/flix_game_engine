pub mod Render3d.Internal.GlEviction {
    import fge.gl.GlContext
    use Render3d.GlState.{State}
    use Render3d.{vertexBudget}
    use Render3d.Internal.GlMeshes.{meshAllocator}
    use Render3d.Internal.Eviction.{noteEvictions}

    /// 頂点の合計が上限に収まるまで、形を捨てる（捨てる順は meshEvictions・選ぶのは Render3d.MeshTable.trim）。捨てた形があれば真。
    pub def trimToBudget(gl: GlContext, state: State, gen: Int64): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { preloadRef = preloadRef, meshes = meshes, counts = counts, planner = planner | _ } = state;
        let preloaded = Ref.get(preloadRef)#meshes;
        let victims = Render3d.MeshTable.trim(meshes, meshAllocator(gl, state), gen, vertexBudget(), preloaded);
        // WhyNot: 捨てる物が無いコマで知らせない — 今のコマで使う形だけで上限を超えていると、毎コマ同じ知らせが出る。
        if (List.isEmpty(victims)) false
        else {
            noteEvictions(counts, planner, victims, preloaded);
            true
        }
    }
}
