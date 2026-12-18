pub mod Plugin.InfluenceMap {
    pub def sample(sources:List[s], influence:(s,p) -> Float64, pos:p):Float64 =
        List.foldLeft((v,source) -> v+influence(source,pos),0.0,sources)

    pub def build(points:List[p], sources:List[s], influence:(s,p) -> Float64):Map[p,Float64] with Order[p] =
        List.foldLeft((m,p) -> Map.insert(p,sample(sources,influence,p),m),Map.empty(),points)

    pub def combine(layers:List[(Float64,Map[p,Float64])], pos:p):Float64 with Order[p] =
        sample(layers,(layer,q) -> fst(layer)*(Map.get(q,snd(layer)) |> Option.getWithDefault(0.0)),pos)
}
