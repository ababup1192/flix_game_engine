/// ウィンドウを持つプロセスの終了要求と解放。GLFW を作ったスレッドからだけ使う。
pub mod LwjglLayer.Internal.WindowControl {
    import java.io.File
    import java.lang.{IllegalStateException, System, Throwable}

    /// 親が起動ごとに作ったディレクトリ。通常起動ではファイルを扱わない。
    pub def directory(): Option[String] \ IO =
        let control = run { Sys.Env.getVar("FGE_WINDOW_CONTROL") } with Sys.Env.runWithIO;
        match control {
            case Some(path) => if ((new File(path)).isAbsolute()) Some(path) else None
            case None => None
        }

    /// 使い回されたディレクトリの古い完了通知を親に読ませない。
    pub def mark(control: Option[String], name: String): Unit \ IO =
        Option.forEach(path -> {
            if ((new File(path, name)).createNewFile()) ()
            else throw new IllegalStateException("window control: duplicate " + name + " in " + path)
        }, control)

    /// 読み込み中の要求も、最初の終了判定で拾う。以降は50msごとに確認する。
    pub def stopRequested(): (Unit -> Bool \ IO) \ IO =
        match directory() {
            case None => () -> false
            case Some(path) =>
                let stop = new File(path, "stop");
                poll(() -> System.nanoTime(), () -> stop.isFile())
        }

    /// 一度受け付けた終了要求は親の後片付けで消えても取り消さない。
    pub def poll(now: Unit -> Int64 \ IO, requested: Unit -> Bool \ IO): (Unit -> Bool \ IO) \ IO =
        let last = unsafe { Read[Global], Write[Global] } as IO { Ref.fresh(Global, None) };
        () -> unsafe { Read[Global], Write[Global] } as IO {
            let time = now();
            match Ref.get(last) {
                case Some((_, true)) => true
                case Some((at, _)) if time - at < 50000000i64 => false
                case _ =>
                    let stop = requested();
                    Ref.put(Some((time, stop)), last);
                    stop
            }
        }

    /// ゲームが例外で抜けた場合も、解放を最後まで試して最初の例外を返す。
    // WhyNot: JVM の shutdown hook はウィンドウを作ったスレッドで実行されない。
    pub def withCleanup(runGame: Unit -> a \ ef, steps: List[(String, Unit -> Unit \ IO)]): a \ ef + IO =
        let result = try { Ok(runGame()) } catch { case e: Throwable => Err(e) };
        let managed = Option.nonEmpty(directory());
        let finished = List.foldLeft((previous, step) -> {
            let (name, release) = step;
            if (managed) println("[window] " + name) else ();
            try {
                release();
                previous
            } catch {
                case e: Throwable =>
                    println("[window] failed: " + name + ": " + e.toString());
                    match previous {
                        case Ok(_) => Err(e)
                        case Err(_) => previous
                    }
            }
        }, result, steps);
        match finished {
            case Ok(value) => value
            case Err(e) => throw e
        }
}
