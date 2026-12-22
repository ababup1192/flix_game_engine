pub mod App.Preload {
    /// 固定の候補から 3D の先読みを組む。stack は各候補に掛ける PostStack（使わないなら None）。
    /// App の作成時に 1 回だけ呼び、App.withPreload3d に渡す。key は候補を区別する名前。
    /// 同じ名前の集まりと絵には全候補で同じ中身を使う。中身がプレイ中に替わる場合は App.preload3d を使う。
    pub def fromScenes(key: GameEngine.StaticKey, stack: Option[PostStack.Stack], candidates: List[Scene3d.Scene3dCmd]): App.Preload3d[w] =
        let groups = candidates |> List.flatMap(s -> s#groups) |> unique(g -> Scene3d.staticGroupFieldsOf(g)#name);
        let textures = candidates |> List.flatMap(s -> s#textures) |> unique(Texture3d.name);
        // WhyNot: 変種が同じ場面でも出てくる形と材質は違う。先に場面をまとめない。
        let instances = (candidates |> List.flatMap(s -> s#instances ::: List.map(MultiMesh3d.headOf, s#multiMeshes))) :::
                        List.flatMap(Scene3d.groupInstancesOf, groups);
        let scenes = candidates |> List.flatMap(passesOf(stack)) |> unique(App.Internal.AutoPreload.variantKeyOf)
            |> List.map(s -> { textures = textures, instances = Nil, groups = Nil, multiMeshes = Nil, billboards = Nil | s });
        let variants = scenes |> List.filterMap(s -> match s#output {
            case Scene3d.Output.Depth(_) => None
            case Scene3d.Output.Color =>
                let v = Scene3d.preloadVariantOf(s);
                if (Scene3d.Backend.preloadVariantKey(v) == "") None else Some(v)
        }) |> unique(Scene3d.Backend.preloadVariantKey);
        { instances = _ -> instances, key = _ -> key, variants = _ -> variants,
          scenes = _ -> scenes, groups = _ -> groups, textures = _ -> textures }

    // WhyNot: 元の場面からだけでは PostStack が足す深度パスや AO の変種が分からない。
    def passesOf(stack: Option[PostStack.Stack], scene: Scene3d.Scene3dCmd): List[Scene3d.Scene3dCmd] = match stack {
        case None => scene :: Nil
        case Some(s) =>
            let world = Render.scene3d(Vec2.zero(), scene) :: Nil;
            let built = PostStack.build({ size = scene#size, clear = Color.rgb(0.0, 0.0, 0.0), world = world }, s);
            let found = App.Internal.AutoPreload.scenesOfPlan(built#plan);
            if (List.isEmpty(found)) scene :: Nil else found
    }

    def unique(key: a -> String, xs: List[a]): List[a] = region rc {
        let seen = MutSet.empty(rc);
        xs |> List.filter(x -> {
            let k = key(x);
            if (MutSet.memberOf(k, seen)) false else { MutSet.add(k, seen); true }
        })
    }
}
