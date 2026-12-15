pub mod Render3d.WebGpuRenderer.Internal.Submission {
    use Render3d.WebGpuRenderer.{Renderer, RendererData, Host}
    use Render3d.WebGpuRenderer.Internal.State.{frameStateOf, storesOf}
    use Render3d.WebGpuMaterials
    use Render3d.WebGpuShadows

    /// 2D の描き手が encoder を submit した後に呼ぶ（1 体ごとの値の buffer と場面の値を頭から書き直せる）。
    pub def resetAfterSubmit(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({materials = materials | _}) = r;
        let {epoch = epoch, instanceUsed = instanceUsed, poseGroups = poseGroups, posesUsed = posesUsed, written = written | _} = frameStateOf(r);
        let {screen = screen, shadows = shadows | _} = storesOf(r);
        Render3d.WebGpuRenderer.Internal.Visibility.afterSubmit(frameStateOf(r)#visibility);
        Array.put(0, 0, instanceUsed);
        Array.put(0, 0, posesUsed);
        Array.put(Array.get(0, epoch) + 1i64, 0, epoch);
        Ref.get(poseGroups) |> List.forEach(g -> g.release());
        Ref.put(Nil, poseGroups);
        WebGpuShadows.afterSubmit(shadows);
        WebGpuMaterials.afterSubmit(materials);
        Render3d.WebGpuScreenPasses.afterSubmit(screen);
        Ref.put(Set.empty(), written)
    }

    /// 積んだ pass を submit し、1 体ごとの値と場面の値を頭から書けるようにする（積んだ pass が無く submit しなかった時も、書いた物を読む pass が無いので頭から書いてよい）。
    pub def flushHost(r: Renderer, host: Host): Unit \ IO =
        host#flush();
        resetAfterSubmit(r)
}
