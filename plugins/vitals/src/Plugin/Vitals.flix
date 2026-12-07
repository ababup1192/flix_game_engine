// Plugin.Vitals — 体力・無敵時間・のけぞり。呼ばれるだけの純粋な関数と record（World も Doc も引かない）。
// 単位: 時間は秒・のけぞりは呼び手が決めた向きと大きさの Vec2（動かすのは呼び手）。
pub mod Plugin.Vitals {

    use fge::Vec2

    pub type alias Vitals = { hp = Int32, maxHp = Int32, invulnLeft = Float64, knock = Vec2.Vec2 }

    /// 満タンで始める。
    pub def init(maxHp: Int32): Vitals =
        { hp = maxHp, maxHp = maxHp, invulnLeft = 0.0, knock = Vec2.zero() }

    /// amount を引く（0 で止まる）。無敵中・死んでいる時は変えず false。knock は呼び手が決めた押し返しの向き。
    /// WhyNot: 犠牲者の位置を引数に取らない。向きの決め方（横だけ・斜め）はゲームごとに違い、Plugin が決めると作り直しになる。
    pub def hurt(amount: Int32, knock: Vec2.Vec2, invulnSeconds: Float64, v: Vitals): (Vitals, Bool) =
        if (isInvulnerable(v) or isDead(v)) (v, false)
        else ({ hp = Int32.max(0, v#hp - amount), invulnLeft = invulnSeconds, knock = knock | v }, true)

    /// amount だけ戻す（maxHp を超えない・死んでいれば戻さない）。
    pub def heal(amount: Int32, v: Vitals): Vitals =
        if (isDead(v)) v else { hp = Int32.min(v#maxHp, v#hp + amount) | v }

    /// 無敵を dt 秒ぶん減らす。無敵が切れたらのけぞりも消す。
    pub def tick(dt: Float64, v: Vitals): Vitals =
        let left = Float64.max(0.0, v#invulnLeft - dt);
        { invulnLeft = left, knock = if (left <= 0.0) Vec2.zero() else v#knock | v }

    pub def isDead(v: Vitals): Bool = v#hp <= 0

    pub def isInvulnerable(v: Vitals): Bool = v#invulnLeft > 0.0

    /// 無敵の間だけ点滅する（t は World の積み上げ秒）。true の間は絵を描かない。1 秒に 5 回消える。
    pub def isBlinking(t: Float64, v: Vitals): Bool =
        isInvulnerable(v) and Float64.floor(t * 10.0) - 2.0 * Float64.floor(t * 5.0) >= 1.0
}
