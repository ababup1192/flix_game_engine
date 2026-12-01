// 校舎の見た目（階ごとの集まり）と当たり判定の箱の食い違い（World.collisionProblems）: 見えない壁と、外へ抜ける穴が無い。
// 配置の表（assets/school/layout.json）を置き直したら、このテストが止める。
mod TestSchoolCheck {
    use fge::{App, BackgroundLoad, HeadlessLoad, Resources, Scene3d, Texture3d}

    def app(): App.App[Resources.With[Res.Res, World.World], {}] \ IO = run { Game.app(HeadlessLoad.handle(Controls.loadDocs)) } with Fs.FileRead.runWithIO

    @Test
    def testSchoolHasNoInvisibleWallOrEscapeHole(): Unit \ Assert + Fs.FileRead + IO =
        let started = App.startOrBug(app(), "at", Map.empty());
        Assert.assertEq(expected = Nil, Resources.read((res, _) -> World.collisionProblems(res), started))

    /// 校舎の見た目の指紋: 階ごとの集まりの中身の名前と、場面に渡す絵の名前。
    def shapeOf(s: School.School): (List[(Int32, List[String])], List[String]) =
        (s#groups |> Map.toList |> List.map(e -> (fst(e), Scene3d.staticGroupFieldsOf(snd(e))#items |> List.map(fst))),
         s#textures |> List.map(Texture3d.name))

    /// 全部を最初から読んだ校舎の指紋と、建物と小物を空にして 1 つずつ withLoaded で置き直した校舎の指紋。
    def loadedShapes(): ((List[(Int32, List[String])], List[String]), (List[(Int32, List[String])], List[String])) \ Fs.FileRead + IO =
        let docs = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        let (bundlesLoaded, _) = run { HeadlessLoad.handle(() -> BackgroundLoad.start(docs#bundleGroup)) } with Fs.FileRead.runWithIO;
        let (modelsLoaded, _) = run { HeadlessLoad.handle(() -> BackgroundLoad.start(docs#modelGroup)) } with Fs.FileRead.runWithIO;
        let bare = Res.build({ assets = { floors = Map.empty(), props = Map.empty() | docs#assets } | docs });
        let arrived = Map.union(bundlesLoaded, modelsLoaded) |> Map.foldLeftWithKey((acc, key, result) -> Res.withLoaded(key, result, acc), bare);
        (shapeOf(Res.build(docs)#school), shapeOf(arrived#school))

    /// 校舎の束が全部届いた後に、人物と持ち物の束が届いた時の、場面に渡す絵の名前（持ち物は集まりに入らないので、絵だけが増える）。
    def texturesWithModelsLast(): List[String] \ Fs.FileRead + IO =
        let docs = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        let (bundlesLoaded, _) = run { HeadlessLoad.handle(() -> BackgroundLoad.start(docs#bundleGroup)) } with Fs.FileRead.runWithIO;
        let (modelsLoaded, _) = run { HeadlessLoad.handle(() -> BackgroundLoad.start(docs#modelGroup)) } with Fs.FileRead.runWithIO;
        let bare = Res.build({ assets = { floors = Map.empty(), props = Map.empty() | docs#assets } | docs });
        let place = (loaded, start) -> Map.foldLeftWithKey((acc, key, result) -> Res.withLoaded(key, result, acc), start, loaded);
        snd(shapeOf(place(modelsLoaded, place(bundlesLoaded, bare))#school))

    /// 持ち物が最後に届いても、場面に渡す絵に持ち物の絵が入る
    @Test
    def testItemsArrivingLastStillReachTheSceneTextures(): Unit \ Assert + Fs.FileRead + IO =
        let docs = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        Assert.assertEq(expected = snd(shapeOf(Res.build(docs)#school)), texturesWithModelsLast())

    /// 後から 1 つずつ届いた形を withLoaded で置いた校舎は、全部を最初から読んで組んだ校舎と、階ごとの集まりと絵が同じ
    @Test
    def testArrivalsBuildTheSameSchoolAsLoadingEverythingUpFront(): Unit \ Assert + Fs.FileRead + IO =
        let (full, arrived) = loadedShapes();
        Assert.assertEq(expected = full, arrived)
}
