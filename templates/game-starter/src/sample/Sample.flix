// Sample — 見本の主人公（矢印キーで動く物）の規則。骨組み（World・Res・View・Controls）を引かない葉。
// 盤の大きさ・絵の倍率・速さ・軸は引数で受け、World が自分の値を渡す（骨組みへ向かう参照を作らない）。
// 外し方は AGENTS.local.md の「見本の部分」。
mod Sample {

    use fge::{App, Num, PxSprite, PxSpriteDoc, Vec2}

    /// 盤の大きさ（design の px）。
    pub type alias Board = { width = Float64, height = Float64 }

    /// 入力の向き（横・縦の軸値。-1 / 0 / +1）。
    pub type alias Axis = { x = Float64, y = Float64 }

    /// 初めの位置。主人公は盤の真ん中。
    pub def init(board: Board): Vec2.Vec2 =
        { x = board#width / 2.0, y = board#height / 2.0 }

    /// 主人公の大きさ = 絵の大きさ。
    /// WhyNot: 固定値にしない。絵だけ大きくして当たりが古いまま、という食い違いが出る。
    /// 絵がまだ読めていないときだけ 16×16 にする（fail-open）。
    pub def heroBox(sprites: PxSpriteDoc.Doc, scale: Int32): Vec2.Vec2 =
        PxSprite.sizeOf(sprites, "hero", "idle", scale)
            |> Option.getWithDefault({ x = 16.0, y = 16.0 })

    /// 中心を p に置く（盤の外は内へ寄せる）。
    pub def place(board: Board, box: Vec2.Vec2, p: Vec2.Vec2): Vec2.Vec2 =
        { x = Num.clamp(box#x / 2.0, board#width - box#x / 2.0, p#x),
          y = Num.clamp(box#y / 2.0, board#height - box#y / 2.0, p#y) }

    /// 軸の向きに speed（px/秒）で dt 秒ぶん動かす。端で止まるのはルール。
    pub def step(board: Board, box: Vec2.Vec2, speed: Float64, axis: Axis, dt: Float64, p: Vec2.Vec2): Vec2.Vec2 =
        place(board, box, { x = p#x + axis#x * speed * dt, y = p#y + axis#y * speed * dt })

    /// このフレームのキーを軸へ。操作ごとのキーの列（keys Doc）のどれか 1 つでも押されていれば効き、
    /// 逆向きが同時なら打ち消して 0。
    pub def axisOf(frame: App.Frame, keys: KeysDoc.Doc): Axis =
        let held = ks -> List.exists(k -> App.isDown(k, frame), ks);
        let axis = (negDown, posDown) ->
            (if (posDown) 1.0 else 0.0) - (if (negDown) 1.0 else 0.0);
        let k = KeysDoc.rec(keys);
        { x = axis(held(k#left), held(k#right)),
          y = axis(held(k#up), held(k#down)) }
}
