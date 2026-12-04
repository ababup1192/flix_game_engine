// BenchMultiCheck — MULTI=1 の置き方が MULTI=0（Sprite の列）と同じ Drawable の列になるかを n・t ごとに比べる。
// Drawable の列が同じなら、描き手（GL・WebGPU・ブラウザ・CPU）へ渡る物が同じで、絵はバイトで一致する。

mod BenchMultiCheck {
    use fge::{DrawCmd, GpuHandle, Render}

    /// 区間の n と t で、Sprite の列と群れが作る Drawable の列の食い違った数を出す（0 が合格）。
    // WhyNot: 窓も PNG も使わず Drawable で比べる — 描き手の手前で同じなら、描き手ごとの capture は同じ入力を受ける。
    pub def main(): Unit \ IO =
        let sprites = (n: Int32, t: Float64) -> List.range(0, n) |> List.map(i -> { at = Bench.centerOf(i, t), item = Render.sprite("kind_0", 10) });
        let info = _ -> Some({ id = GpuHandle.wrapTextureId(0), width = 16.0, height = 16.0 });
        let keys = items -> fst(Render.drawWith(info, items)) |> List.map(d -> {
            let spec = DrawCmd.toSpec(d);
            ((spec#texture, spec#position#x, spec#position#y, spec#scale#x, spec#scale#y),
             (spec#rotation, spec#color#r, spec#color#g, spec#color#b, spec#alpha),
             (spec#uvOffset#x, spec#uvOffset#y, spec#uvScale#x, spec#uvScale#y, spec#zIndex),
             (spec#blend, spec#centered))
        });
        let diff = (n: Int32, t: Float64) ->
            List.zip(keys(sprites(n, t)), keys(Bench.kindGroup(n, t)))
                |> List.filter(p -> fst(p) != snd(p))
                |> List.length;
        let cases = (1000, 0.0) :: (5000, 1.37) :: (20000, 9.81) :: Nil;
        cases |> List.forEach(c -> {
            let (n, t) = c;
            println("[multi-check] n=${n} t=${t} sprites=${List.length(keys(sprites(n, t)))} group=${List.length(keys(Bench.kindGroup(n, t)))} different=${diff(n, t)}")
        })
}
