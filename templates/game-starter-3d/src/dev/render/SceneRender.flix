mod SceneRender {
    use fge::{Color, HeadlessLoad, Resources, Scene3d, ShotOut}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())

    pub def all(): Unit \ IO = ShotOut.allMain(spec())

    /// 生成した PNG のパス列を返す（POST /render もこれを呼ぶ）。
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())

    /// ブラウザ版のシェーダーの記録（web/shader-variants.json）が覆うべき 3D の場面: 全部の描き出しの場面の 3D の場面（test/TestShaderVariants が読む）。
    pub def shaderScenes(): List[Scene3d.Scene3dCmd] \ IO =
        let res = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        // 遮蔽が起こらない場面だけでもブラウザ向けの輪郭用シェーダーを記録する。
        let view = View.sceneInOf(res, World.begin(res, World.initial()));
        let visibility = { outline = 1.0 | view#pov#visibility };
        let rim = SceneView.sceneOf({ pov = { visibility = visibility | view#pov } | view });
        rim :: (Shots.names() |> List.filterMap(name -> Shots.worldOf(name, res)) |> List.map(w -> SceneView.sceneOf(View.sceneInOf(res, w))))

    // WhyNot: 地の色を project.json の clearColor（空色）にしない — 3D の場面が全面を覆うので画素は同じだが、PNG の鍵が変わり全場面を描き直す。
    def spec(): ShotOut.Spec[Resources.With[Res.Res, World.World]] =
        { loadApp = () -> Game.app(HeadlessLoad.handle(Controls.loadDocs)), scale = 2, cfg = c -> { background = Color.rgb(0.0, 0.0, 0.0) | c } }
}
