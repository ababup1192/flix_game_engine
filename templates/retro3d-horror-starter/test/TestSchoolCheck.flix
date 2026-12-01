// 校舎の見た目（階ごとの集まり）と当たり判定の箱の食い違い（World.collisionProblems）: 見えない壁と、外へ抜ける穴が無い。
// 配置の表（assets/school/layout.json）を置き直したら、このテストが止める。
mod TestSchoolCheck {
    use fge::{App, BackgroundLoad, HeadlessLoad, Resources, Scene3d, Texture3d}

    /// 校舎の見た目の指紋: 階ごとの集まりの中身の名前と、場面に渡す絵の名前。
    def shapeOf(s: School.School): (List[(Int32, List[String])], List[String]) =
        (s#groups |> Map.toList |> List.map(e -> (fst(e), Scene3d.staticGroupFieldsOf(snd(e))#items |> List.map(fst))),
         s#textures |> List.map(Texture3d.name))

    /// 校舎の組み立ての 3 つの確かめを、docs と束とモデルの読み込みと Res の組みを 1 回で済ませて並べる。
    /// 1. 見えない壁と外へ抜ける穴が無い（World.collisionProblems。起動した World に対して）
    /// 2. 後から 1 つずつ届いた形を withLoaded で置いた校舎は、全部を最初から読んで組んだ校舎と、階ごとの集まりと絵が同じ
    /// 3. 持ち物が最後に届いても、場面に渡す絵に持ち物の絵が入る（人物と持ち物の束を、校舎の束より後に置いても同じ）
    // WhyNot: 3 本の @Test に分けない — 重い読み込みと Res の組みを別々に 3 回やり直し、このテストの時間のほとんどになっていた。Flix には大域の値が無く、JVM をまたぐ共有（System.getProperties）は並列で錠が要る重い道具になる。1 つの準備を 1 つの assertEq にまとめる（quality-assurance の「場面・状態のテストはまとめる」）。
    @Test
    def testSchoolBuildsConsistentlyAndHasNoInvisibleWallOrEscapeHole(): Unit \ Assert + Fs.FileRead + IO =
        let docs = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        let started = App.startOrBug(Game.app(docs), "at", Map.empty());
        let problems = Resources.read((res, _) -> World.collisionProblems(res), started);
        let full = Resources.read((res, _) -> shapeOf(res#school), started);
        let (bundlesLoaded, _) = run { HeadlessLoad.handle(() -> BackgroundLoad.start(docs#bundleGroup)) } with Fs.FileRead.runWithIO;
        let (modelsLoaded, _) = run { HeadlessLoad.handle(() -> BackgroundLoad.start(docs#modelGroup)) } with Fs.FileRead.runWithIO;
        let bare = Res.build({ assets = { floors = Map.empty(), props = Map.empty() | docs#assets } | docs });
        let place = (loaded, start) -> Map.foldLeftWithKey((acc, key, result) -> Res.withLoaded(key, result, acc), start, loaded);
        let arrived = shapeOf(place(Map.union(bundlesLoaded, modelsLoaded), bare)#school);
        let modelsLast = snd(shapeOf(place(modelsLoaded, place(bundlesLoaded, bare))#school));
        Assert.assertEq(expected = (Nil, full, snd(full)), (problems, arrived, modelsLast))
}
