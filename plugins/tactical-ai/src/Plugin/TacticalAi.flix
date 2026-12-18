pub mod Plugin.TacticalAi {
    // 先頭を1とし、手番が遠いほど優先度を落とす。
    pub def urgency(matches:a -> Bool, upcoming:List[a]):Float64 =
        List.foldLeft((v,a) -> if(matches(a)) 1.0 else v*0.5,0.0,List.reverse(upcoming))

    pub def available(keyOf:a -> k, reserved:Set[k], candidates:List[a]):List[a] with Order[k] =
        List.filter(x -> not Set.memberOf(keyOf(x),reserved),candidates)

    pub def formation(quality:(a,p) -> Float64, allies:List[a], pos:p):Float64 =
        List.foldLeft((best,a) -> {let q=quality(a,pos); if(q>best) q else best},0.0,allies)

    // 既に予定した攻撃で倒せる分を差し引く。独立した撃破確率を受け取る。
    pub def remaining(chances:List[Float64]):Float64 =
        List.foldLeft((v,p) -> v*(if(p>=1.0) 0.0 else if(p<=0.0) 1.0 else 1.0-p),1.0,chances)

    pub def followUp(before:a -> Bool, canHelp:a -> Bool, upcoming:List[a]):Float64 =
        urgency(canHelp,List.takeWhile(a -> not before(a),upcoming))
}
