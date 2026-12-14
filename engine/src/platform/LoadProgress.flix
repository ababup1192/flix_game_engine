// LoadProgress — 起動の読み込みの進み具合を、区切りごとにバックエンドへ知らせる。並列の仕事と絵のデコード、後回しの素材の取り具合も handler に任せる。
//
// op を呼べるのはループが回る前（起動の読み込み）だけ。imageDecoder と downloads が返す関数の組は、受け取った後はループの中でも呼べる
// （ループの中で区切って読むのは BackgroundLoad と App.withBackgroundLoad）。
//
// 最初のコマを描くまでの読み込み（main の中の Doc・形・絵の解読、App の init と startupSystems）の間は
// ゲームのループが回っていないので、誰もウィンドウのイベントを poll しない。数秒続くと OS が応答なしと見なす。
// 知らせを受けたバックエンド（実機は LwjglLayer）が起動画面を進め、イベントを poll する。
// 1 つの区切りの中はエンジンが割り込めないので、本体のスレッドで知らせの間が 0.5 秒を超えないように区切る。
//
// 並列（スレッド）と絵のデコードは機種の物なので engine は持たない。handler の組:
//   デスクトップ = LwjglLayer（スレッドの pool・javax.imageio）・画面なしとテスト = HeadlessLoad.handle（同じ）・
//   runNoop = 順に回す（知らせは捨てる）。並列の handler が守る決まりは LoadProgress.Conformance で確かめる。

/// 起動の読み込みの進み具合（区切りごとに 1 回）と、読み込みの仕事を回す口。
pub eff LoadProgress {
    /// phase = 今やっていること（起動画面の字）・done / total = その中の何本目 / 全何本（total 0 以下は本数不明）。
    /// handler は必ず k を呼んで返す。RenderTarget を開いたまま（Pass に描いている途中で）呼ばない。
    def report(phase: String, done: Int32, total: Int32): Unit

    /// tasks を全部回してから戻る（並列にするかは handler が決める・ゲームは parMapWithProgress から使う）。
    /// handler の決まり: 最初に (phase, 0, n)・1 つ終わるたびに (phase, 終わった数, n) を知らせ、並列で回すなら
    /// 何も終わらない間も 50 ms ごとに知らせる。仕事が例外を投げたら残りを止め、同じ例外で抜ける。空の並びは何もしない。
    def runTasks(phase: String, tasks: List[Unit -> Unit \ IO]): Unit

    /// PNG / JPEG を画素に戻すデコーダー。読み込みの関数の頭（本体のスレッド）で受け取り、並列の仕事へ引数で渡す
    /// （仕事の中から op は呼べない — effect の handler はスレッドをまたがない）。
    def imageDecoder(): ImageData.ImageDecoder

    /// 後回しの素材（project.json の web.deferred）の取り具合を引く関数の組。読み込みの頭で受け取り、ループの中で使う。
    /// 後回しの無い機種（デスクトップ・画面なし）は localDownloads()。
    def downloads(): LoadProgress.AssetDownloads
}

pub mod LoadProgress {

    /// 読み込みの状態（Bevy の LoadState）。Queued = 行列で待つ・Downloading = 取っている・Downloaded = 取れて解く順番待ち・
    /// Loaded = 使える・Failed = 取れない・解けない（理由）。
    /// 2 つの物に使う。道（AssetDownloads#stateOf）: 素材 1 本。Loaded は絵なら登録した・音なら解いた・ほかの files は取れた時。
    /// 取れずに Failed になった道は、機種が間を置いて Queued へ戻す（見つからない道は戻さない）。
    /// 鍵（BackgroundLoad.stateOf）: BackgroundLoad のグループの鍵 1 つ（道の組）。Downloaded = 鍵の道が全部届いた・
    /// Loaded = decode して store へ渡した。道が Loaded でも、鍵は decode するまで Downloaded。
    pub enum LoadState with Eq, ToString {
        case Queued
        case Downloading
        case Downloaded
        case Loaded
        case Failed(String)
    }

    /// 1 コマに解いてよい量（Unity の backgroundLoadingPriority）。Paused = 解かない（文字送り中など画面が動いていて止まりが見える）・
    /// Idle(ms) = 1 回の止まりを許す長さ（タップ待ち・タイトル）・Covered(ms) = 画面が隠れている（暗転中）。
    pub enum DecodeBudget with Eq, ToString {
        case Paused
        case Idle(Float64)
        case Covered(Float64)
    }

    /// 後回しの素材を引く関数の組（どれもループの中で呼べる）。
    /// stateOf = 論理の道 1 本の状態（後回しでない道は Loaded）・missing = 後回しで、まだ届いて（登録されて）いない名前
    /// （project.json の textures と sounds の名前。名前の無い素材は道）・request = 道を並べた順で行列の頭へ（取れずに Failed の道も戻す）・
    /// release = 道の生のバイトを捨てる（後回しの道だけ。捨てた道は読めなくなる。BackgroundLoad が鍵を解いた後に呼ぶ）・
    /// setBudget = このコマの予算を機種へ渡す（届いた 2D の絵の登録が従う。ゲームは呼ばない — App の step が毎コマ呼ぶ）・
    /// spentMs = このコマに機種が届いた絵の登録に使った ms（App の step が自分の解く時間に足し、1 コマで予算を 2 回使わない）・
    /// missingGen = missing が変わるたびに増える数（App のループが毎コマ集まりを作り直さないための目印）・
    /// policyOf = 名前の扱い（project.json の web.deferredPolicy の onMissing と group。表に無い名前は両方 None = 種類の既定）・
    /// getCodeLoadState = 後から取る wasm の状態（分けていない束とデスクトップはいつも Loaded）・
    /// isSplashShowing = 頁が押した後のロゴを出している間か・setLoadWait = 今の待ちを機種へ知らせる（App のループが変わった時だけ呼ぶ）・
    /// preparsedOf = 鍵（ImageData.ImageDecoder の versionedKey）の素材を、機種がメインの外で解いた結果（ブラウザの glb の Web Worker。
    /// 無い・まだ・解けなかった時と、デスクトップはいつも None。Model3d.decode が開ける）。
    pub type alias AssetDownloads = {
        stateOf = String -> LoadState \ IO,
        missing = Unit -> Set[String] \ IO,
        request = List[String] -> Unit \ IO,
        release = List[String] -> Unit \ IO,
        setBudget = DecodeBudget -> Unit \ IO,
        spentMs = Unit -> Float64 \ IO,
        missingGen = Unit -> Int32 \ IO,
        policyOf = String -> MissingPolicy \ IO,
        getCodeLoadState = Unit -> LoadState \ IO,
        isSplashShowing = Unit -> Bool \ IO,
        setLoadWait = Option[LoadWait] -> Unit \ IO,
        preparsedOf = String -> Option[Preparsed] \ IO
    }

    enum PreparsedData { case PreparsedData(LoadProgress.Internal.PreparsedParts) }

    /// 機種がメインの外で解いた結果の入れ物（作るのは機種の handler だけ・ゲームは作らない）。
    pub type alias Preparsed = PreparsedData

    /// 届いていない素材を使おうとした時の扱い。Wait = 届くまで待つ・Placeholder = 描かずに（フォントは先頭のフォントで）進む・Skip = 鳴らさずに進む。
    /// 絵とフォントは Wait と Placeholder、音は Wait と Skip を使う（Placeholder と Skip はどちらも「待たない」と読む）。
    pub enum OnMissing with Eq, ToString {
        case Wait
        case Placeholder
        case Skip
    }

    /// 名前 1 つの扱い。onMissing = None は種類の既定（絵は待つ・一発の音は鳴らさず進む・ループの音は待たずに届いたら鳴る。ブラウザ版はフォントに placeholder を渡す）・
    /// group = 押した時の待ちで一緒に待つ組の名前（Unity の Addressables の group）。
    pub type alias MissingPolicy = { onMissing = Option[OnMissing], group = Option[String] }

    /// 表に載っていない名前の扱い（両方 None）。
    pub def defaultPolicy(): MissingPolicy = { onMissing = None, group = None }

    /// 待っている物の種類。Code = 後から取る wasm・Assets = 後回しの素材。
    pub enum LoadWaitReason with Eq, ToString {
        case Code
        case Assets
    }

    /// App のループが待っている所。names = まだ届いていない名前（並びは字の順）・waited = 待ち始めてからの秒・
    /// progress = 待ち始めた時の数のうち届いた割合（0..1・Code だけの待ちは 0）・pressed = 押した所まで戻して待っているか（偽は前の World で止まっている）。
    pub type alias LoadWait = { reason = LoadWaitReason, names = List[String], waited = Float64, progress = Float64, pressed = Bool }

    /// 後回しの無い機種の組: stateOf と getCodeLoadState はいつも Loaded・missing はいつも空・missingGen と spentMs はいつも 0・
    /// policyOf はいつも defaultPolicy・isSplashShowing はいつも偽・preparsedOf はいつも None・request と release と setBudget と setLoadWait は何もしない。
    pub def localDownloads(): AssetDownloads =
        { stateOf = _ -> checked_ecast(LoadState.Loaded), missing = () -> checked_ecast(Set.empty()),
          request = _ -> checked_ecast(()), release = _ -> checked_ecast(()), setBudget = _ -> checked_ecast(()),
          spentMs = () -> checked_ecast(0.0), missingGen = () -> checked_ecast(0),
          policyOf = _ -> checked_ecast(defaultPolicy()), getCodeLoadState = () -> checked_ecast(LoadState.Loaded),
          isSplashShowing = () -> checked_ecast(false), setLoadWait = _ -> checked_ecast(()), preparsedOf = _ -> checked_ecast(None) }

    /// 知らせを捨て、仕事を順に回す handler（headless の描き出し・動画・テスト・flow の再生）。
    /// imageDecoder を受け取ると止まる（絵を解くなら HeadlessLoad.handle）。
    // WhyNot: runNoop のデコーダーを Err にしない — ゲームの読み込みは絵が読めないと既定値で続けるので、
    // コンパイルは通ったまま e2e・動画・比べる描き出しから部品が黙って消える。
    pub def runNoop(f: Unit -> a \ ef): a \ (ef - LoadProgress) + IO =
        run f() with handler LoadProgress {
            def report(_phase, _done, _total, k) = k(())
            def runTasks(phase, tasks, k) = { runTasksInOrder((_, _, _) -> (), phase, tasks); k(()) }
            def imageDecoder(_k) = bug!("[LoadProgress] runNoop の下で imageDecoder を受け取った。画面なしで絵を解くなら HeadlessLoad.handle で包む（docs/migrations/0.81.0.md）")
            def downloads(k) = k(localDownloads())
        }

    /// tasks を 1 つずつ回し、最初に (phase, 0, n)・1 つ終わるたびに (phase, 終わった数, n) を report へ渡す（空なら何も渡さない）。
    /// 仕事の例外はそのまま抜ける（残りは回さない）。並列にしない handler の runTasks の中身。
    pub def runTasksInOrder(report: (String, Int32, Int32) -> Unit \ ef, phase: String, tasks: List[Unit -> Unit \ IO]): Unit \ ef + IO =
        let n = List.length(tasks);
        if (n == 0) ()
        else {
            report(phase, 0, n);
            tasks |> List.zipWithIndex |> List.forEach(e -> {
                let (i, task) = e;
                task();
                report(phase, i + 1, n)
            })
        }

    /// xs を f で 1 つずつ作り、作るたびに (phase, 作った数, 全部の数) を知らせる（最初に (phase, 0, n)）。
    /// 空の並びは何も知らせない — (phase, 0, 0) は本数不明の知らせと見分けがつかない。
    pub def mapWithProgress(phase: String, f: a -> b \ ef, xs: List[a]): List[b] \ ef + LoadProgress =
        let n = List.length(xs);
        if (n == 0) Nil
        else {
            LoadProgress.report(phase, 0, n);
            xs |> List.zipWithIndex |> List.map(e -> {
                let (i, x) = e;
                let y = f(x);
                LoadProgress.report(phase, i + 1, n);
                y
            })
        }

    /// xs を f で作る（handler が並列に回す・結果の並びは xs のまま）。知らせと例外の決まりは runTasks のとおり
    /// （1 つの要素が長くてもウィンドウが応答し続ける）。f は IO だけ — effect の handler はスレッドをまたがないので、
    /// Fs.FileRead で読む物は先に読んでおき、絵を解くなら先に imageDecoder() で受け取って f へ渡す。空の並びは空を返す。
    pub def parMapWithProgress(phase: String, f: a -> b \ IO, xs: List[a]): List[b] \ IO + LoadProgress =
        let n = List.length(xs);
        if (n == 0) Nil
        else {
            let out: Array[Option[b], Static] = unsafe { Read[Global], Write[Global] } as IO { Array.repeat(Static, n, None) };
            let tasks = xs |> List.zipWithIndex |> List.map(e -> { let (i, x) = e; () -> unsafe { Read[Global], Write[Global] } as IO { Array.put(Some(f(x)), i, out) } });
            LoadProgress.runTasks(phase, tasks);
            unsafe { Read[Global], Write[Global] } as IO { Array.toList(out) } |> List.map(y -> match y {
                case Some(v) => v
                case None    => bug!("LoadProgress.parMapWithProgress: handler の runTasks が全部の仕事を回さずに戻った")
            })
        }
}
