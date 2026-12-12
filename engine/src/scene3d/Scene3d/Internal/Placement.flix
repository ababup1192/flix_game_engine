pub mod Scene3d.Internal.Placement {
    use Scene3d.{Scene3dCmd, Instance3d, Material3d, StaticGroup, StaticGroupData, staticGroupFieldsOf, staticGroup, meshInstance, withMaterial, materialFieldsOf}

    type alias Batches = { loose = List[Instance3d], groups = List[StaticGroup], multi = List[MultiMesh3d.MultiMesh3d] }

    pub def build(prototype: k -> { mesh = Mesh3d.Mesh3d, material = Material3d },
                  rows: List[{ kind = k, at = Vec3.Vec3 }]): Batches with Order[k] =
        let cell = x -> Float64.truncateToInt32(Float64.floor(x / 16.0));
        // 小さい範囲では区画の境界で同じ材質の draw を分断せず、通常のバッチ処理に任せる。
        let compact = List.length(rows) <= 4096 and {
            let bounds = Mesh3d.boundsOfPoints(List.map(row -> row#at, rows));
            let span = Vec3.sub(bounds#max, bounds#min);
            span#x <= 32.0 and span#y <= 32.0 and span#z <= 32.0
        };
        let prepared = List.foldLeft((acc, row) -> {
            let (part, parts) = match Map.get(row#kind, acc#parts) {
                case Some(cached) => (cached, acc#parts)
                case None =>
                    let part = prototype(row#kind);
                    let base = meshInstance(part#mesh, Mat4.identity()) |> withMaterial(part#material);
                    let fields = materialFieldsOf(part#material);
                    let cached = { +eligible = Scene3d.StaticBatch.isCombinable(base) and not fields#decal and not (force fields#seesThrough) | part };
                    (cached, Map.insert(row#kind, cached, acc#parts))
            };
            let at = row#at;
            // 半透明の描画順を種類や区画で変えない。MultiMesh は blend を無効にする。
            if (not part#eligible)
                { parts = parts, loose = withMaterial(part#material, meshInstance(part#mesh, Mat4.translate(at))) :: acc#loose | acc }
            else {
                let key = if (compact) (row#kind, 0, 0, 0) else (row#kind, cell(at#x), cell(at#y), cell(at#z));
                let (_, points) = Map.getWithDefault(key, (part, Nil), acc#cells);
                { parts = parts, cells = Map.insert(key, (part, at :: points), acc#cells) | acc }
            }
        }, { parts = Map.empty(), cells = Map.empty(), loose = Nil }, rows);
        Map.toList(prepared#cells) |> List.zipWithIndex |> List.foldLeft((acc, entry) -> {
            let (index, (_, (part, points))) = entry;
            let count = List.length(points);
            let placed = at -> withMaterial(part#material, meshInstance(part#mesh, Mat4.translate(at)));
            if (count < 4 or (compact and count < 2000))
                { loose = List.append(List.map(placed, points), acc#loose) | acc }
            else if (count < 48) {
                let items = List.reverse(points) |> List.mapWithIndex((i, at) -> ("${i}", placed(at)));
                { groups = staticGroup("placement-${index}", items) :: acc#groups | acc }
            } else {
                let positions = List.toVector(List.reverse(points));
                let mesh = MultiMesh3d.build(part#mesh, count, i -> Mat4.translate(Vector.get(i, positions)))
                    |> MultiMesh3d.withMaterial(part#material);
                { multi = mesh :: acc#multi | acc }
            }
        }, { loose = List.reverse(prepared#loose), groups = Nil, multi = Nil })

    pub def apply(batches: Batches, scene: Scene3dCmd): Scene3dCmd =
        let loose = batches#loose;
        {
            instances = if (List.isEmpty(loose)) scene#instances else List.append(scene#instances, loose),
            groups = addPlacementGroups(batches#groups, scene#groups),
            multiMeshes = if (List.isEmpty(scene#multiMeshes)) batches#multi else List.append(batches#multi, scene#multiMeshes) | scene
        }

    // 別の placeMany も 0 から番号を振る。描画キャッシュの名前だけを分け、items の参照は変えない。
    def addPlacementGroups(groups: List[StaticGroup], existing: List[StaticGroup]): List[StaticGroup] =
        if (List.isEmpty(existing)) groups
        else if (List.isEmpty(groups)) existing
        else {
            let used = List.map(g -> staticGroupFieldsOf(g)#name, existing) |> List.toSet;
            let unique = List.map(g -> {
                let StaticGroupData.StaticGroupData(fields) = g;
                if (not Set.memberOf(fields#name, used)) g
                else StaticGroupData.StaticGroupData({ name = freeGroupName(fields#name, used, 1) | fields })
            }, groups);
            List.append(unique, existing)
        }

    def freeGroupName(base: String, used: Set[String], index: Int32): String =
        let candidate = "${base}/${index}";
        if (Set.memberOf(candidate, used)) freeGroupName(base, used, index + 1) else candidate
}
