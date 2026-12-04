// SampleView — 見本の主人公の描き（halo・hero）。骨組み（描く値の束・描く元・状態・色票）を引かない葉。
// 描くのに要る値は全部引数で受け、View が自分の値を渡す。外し方は AGENTS.local.md の「見本の部分」。
mod SampleView {

    use fge::{Color, DrawCmd, PxSprite, PxSpriteAtlas, PxSpriteDoc, RawDraw, Render, Sway, Vec2}

    /// 主役の後ろだけ背景を暗く落とす（乗算で重ねる）。主役そのものを明るくするより、
    /// 周りを沈めたほうが背景の絵を殺さずに輪郭が立つ。色は呼ぶ側が決める（黒で沈めると絵が濁る）。
    /// 主人公が出ていない画面（None）では何も描かない。
    pub def halo(hero: Option[Vec2.Vec2], box: Vec2.Vec2, color: Color): List[Render.PlacedItem] =
        hero |> Option.map(p -> Render.glowAt(p, box#x * 1.7, color,
            { alpha = 0.45, blend = DrawCmd.BlendMode.Multiply }, 0))
            |> Option.getWithDefault(Nil)

    /// 主人公（ドット絵）。立ち止まっていても少し上下する — 画面を完全に静止させないため。
    /// 描くのは drawQuad（作ったアトラスから 1 コマ = 1 クアッド）。画素ぶんの四角に開く
    /// PxSprite.draw もあるが、そちらは組む数が絵の大きさに比例するので、キャラが増えた瞬間に重くなる。
    /// 主人公が出ていない画面（None）では何も描かない。
    pub def hero(hero: Option[Vec2.Vec2], box: Vec2.Vec2, t: Float64, sprites: PxSpriteDoc.Doc,
                 atlas: PxSpriteAtlas.Baked, atlasName: String, scale: Int32,
                 fallback: Color): List[Render.PlacedItem] =
        hero |> Option.map(p -> heroAt(p, box, t, sprites, atlas, atlasName, scale, fallback))
             |> Option.getWithDefault(Nil)

    def heroAt(p: Vec2.Vec2, box: Vec2.Vec2, t: Float64, sprites: PxSpriteDoc.Doc, atlas: PxSpriteAtlas.Baked,
               atlasName: String, scale: Int32, fallback: Color): List[Render.PlacedItem] =
        let bob = Sway.wave(t, 0.0, 1.7) * 1.5;
        let topLeft = { x = p#x - box#x / 2.0, y = p#y - box#y / 2.0 + bob };
        let items = PxSprite.drawQuad(sprites, atlas, atlasName, "hero", "idle", topLeft, false, scale, 0);
        if (List.isEmpty(items))
            // fail-open: スプライトが無い・読めないときは差し色の四角。
            { at = topLeft, item = RawDraw.box(box, fallback, 0) } :: Nil
        else
            items
}
