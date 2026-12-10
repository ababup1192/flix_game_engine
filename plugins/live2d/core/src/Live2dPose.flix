// Live2dPose — .pose3.json パーサと排他パーツ不透明度の解決（腕 A / 腕 B の切替など）。

pub mod Live2dPose {

    pub type alias PartEntry = {
        id = String,
        link = List[String]
    }

    pub type alias PoseDoc = {
        fadeInTime = Float64,
        groups = List[List[PartEntry]]
    }

    pub def empty(): PoseDoc =
        { fadeInTime = 0.5, groups = Nil }

    pub def parse(jsonText: String): Result[String, PoseDoc] =
        match Live2dJson.parseObject(jsonText) {
            case Err(e) => Err("pose3.json: ${e}")
            case Ok(root) =>
                let fade = Live2dJson.getFloat("FadeInTime", 0.5, root);
                let groupsRaw = Live2dJson.getArray("Groups", root);
                let groups = List.filterMap(parseGroup, groupsRaw);
                Ok({ fadeInTime = fade, groups = groups })
        }

    def parseGroup(el: Live2dJson.Val): Option[List[PartEntry]] =
        Live2dJson.asArray(el) |> Option.map(entries -> List.filterMap(parseEntry, entries))

    def parseEntry(el: Live2dJson.Val): Option[PartEntry] =
        Live2dJson.asObject(el) |> Option.map(m -> {
            let id = Live2dJson.getString("Id", "", m);
            let links = Live2dJson.getArray("Link", m) |> List.filterMap(Live2dJson.asString);
            { id = id, link = links }
        })

    /// パーツ ID -> インデックス の表を作る。
    pub def partIndexMap(meta: Live2dCore.ModelMeta): Map[String, Int32] =
        let n = Vector.length(meta#partIds);
        List.foldLeft((acc, i) -> Map.insert(Vector.get(i, meta#partIds), i, acc), Map.empty(), List.range(0, n))

    /// 排他グループごとに表示するパーツを 1 つ選び（モーションの PartOpacity 指定で > 0.5 の物があれば優先、
    /// 無ければグループ先頭）、同じグループの他パーツを 0.0 にして Core へ渡す列を組み立てる。
    pub def resolvePartOpacities(doc: PoseDoc, partMap: Map[String, Int32],
                                 motionPartOpacities: Map[String, Float64]): Vector[(Int32, Float64)] =
        let resolvedMap = List.foldLeft((acc, group) -> {
            let activeId = pickActiveId(group, motionPartOpacities);
            List.foldLeft((m, entry) -> {
                let op = if (entry#id == activeId) 1.0 else 0.0;
                let m1 = Map.insert(entry#id, op, m);
                List.foldLeft((m2, linkId) -> Map.insert(linkId, op, m2), m1, entry#link)
            }, acc, group)
        }, motionPartOpacities, doc#groups);
        let pairsRev = Map.foldLeftWithKey((acc, id, op) -> {
            match Map.get(id, partMap) {
                case Some(idx) => (idx, op) :: acc
                case None      => acc
            }
        }, Nil, resolvedMap);
        List.toVector(List.reverse(pairsRev))

    def pickActiveId(group: List[PartEntry], motionOps: Map[String, Float64]): String =
        match List.find(e -> Option.getWithDefault(0.0, Map.get(e#id, motionOps)) > 0.5, group) {
            case Some(e) => e#id
            case None    =>
                match group {
                    case first :: _ => first#id
                    case Nil        => ""
                }
        }
}
