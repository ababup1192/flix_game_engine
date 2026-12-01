// 突き合わせの場面の宣言が、書いた意図の大きさで描かれることを固定する（GL と SoftRaster が同じ絵でも、
// 2 つとも意図と違う大きさなら突き合わせは通ってしまう）。
mod TestScenes {

    use fge::{Annotate, GpuHandle}

    /// spriteNearest の 2 個目「左上 8×8 の区画を 2 倍」は 16×16。中心置きで (80, 40) なので左上は (72, 32)。
    @Test
    def testAtlasRegionDrawsAtRegionTimesScale(): Unit \ Assert =
        let info = _ -> Some({ id = GpuHandle.wrapTextureId(0), width = Scenes.atlasSide(), height = Scenes.atlasSide() });
        let got = Scenes.all()
            |> List.find(scene -> scene#name == "spriteNearest")
            |> Option.flatMap(scene -> scene#items |> List.drop(1) |> List.head)
            |> Option.map(placed -> { let r = Annotate.itemAabb(info, placed); (r#position#x, r#position#y, r#size#x, r#size#y) });
        Assert.assertEq(expected = Some((72.0, 32.0, 16.0, 16.0)), got)
}
