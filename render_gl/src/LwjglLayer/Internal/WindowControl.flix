/// ウィンドウを持つプロセスの終了要求と解放。GLFW を作ったスレッドからだけ使う。
pub mod LwjglLayer.Internal.WindowControl {
    import java.io.File
    import java.lang.{IllegalStateException, Process, System, Throwable}
    import java.util.Objects
    import sun.misc.{Signal, SignalHandler}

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

    /// 終了の信号を受けたことを書くシステムプロパティ。App.Internal.DevTools も同じ名前を読む。
    // WhyNot: render_gl の関数を engine_world から呼ばない — engine_world は描き手を知らない。
    def signalKey(): String = "fge.window.signaled"

    pub def isSignaled(): Bool \ IO = not Objects.isNull(System.getProperty(signalKey()))

    /// Ctrl-C・kill・端末を閉じた信号を、ウィンドウの終了要求に変える。返す関数で元の受け方に戻す。
    // WhyNot: Runtime.addShutdownHook で後片付けを待たない — ゲームが自分で System.exit を呼ぶと、フックは描くスレッドを、描くスレッドはフックを待って固まる。
    // WhyNot: 応答しないゲームを時間で強制終了しない — GPU の仕事の途中で終わると、macOS の WindowServer が落ちることがある。
    pub def handleSignals(): (Unit -> Unit \ IO) \ IO =
        onSignals(() -> {
            if (isSignaled()) ()
            else println("[window] 終了の信号を受けました。GPU とウィンドウを片付けてから閉じます");
            discard System.setProperty(signalKey(), "1")
        })

    /// 起動し直した子のプロセスへ終了を伝える（親だけが先に終わると、ウィンドウが残る）。
    pub def forwardSignals(child: Process): Unit \ IO =
        discard onSignals(() -> child.destroy())

    def onSignals(f: Unit -> Unit \ IO): (Unit -> Unit \ IO) \ IO =
        let restores = List.flatMap(name -> Option.toList(onSignal(name, f)), "INT" :: "TERM" :: "HUP" :: Nil);
        () -> List.forEach(restore -> restore(), restores)

    // WhyNot: 受けられない信号で起動を止めない — Windows に HUP は無く、-Xrs の JVM と jdk.unsupported の無い JRE は受け手を登録できない。
    def onSignal(name: String, f: Unit -> Unit \ IO): Option[Unit -> Unit \ IO] \ IO =
        try {
            let signal = new Signal(name);
            let previous = Signal.handle(signal, new SignalHandler {
                def handle(_this: SignalHandler, _signal: Signal): Unit \ IO = f()
            });
            Some(() -> discard Signal.handle(signal, previous))
        } catch { case _: Throwable => None }

    /// 起動を親に知らせる。同じプロセスで 2 回目に開く時は、前の完了の印を消す。
    pub def markStarted(control: Option[String]): Unit \ IO =
        Option.forEach(path ->
            if (System.getProperty("fge.window.started", "") == path) discard (new File(path, "done")).delete()
            else {
                mark(Some(path), "started");
                discard System.setProperty("fge.window.started", path)
            }, control)

    /// 読み込み中の要求も、最初の終了判定で拾う。以降は50msごとに確認する。
    pub def stopRequested(): (Unit -> Bool \ IO) \ IO =
        let stop = Option.map(path -> new File(path, "stop"), directory());
        poll(() -> System.nanoTime(), () -> isSignaled() or Option.exists(file -> file.isFile(), stop))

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
