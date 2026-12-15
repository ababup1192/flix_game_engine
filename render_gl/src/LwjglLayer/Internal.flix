// LwjglLayer.Internal — 実機のウィンドウの層（LwjglLayer）の中身を置く子のモジュールの親（WebGPU のウィンドウ）。
// ゲームの src と test からは使わない（lint-forbid の app-internal が止める。版を上げると名前も形も知らせずに変わる）。
// WhyNot: LwjglLayer の音・仕事・時計・カーソルの handler を pub に開かない — 子孫の mod からは先祖の pub でない物が見えるので、ここに置けば足りる。
pub mod LwjglLayer.Internal {
    import java.lang.{Object => JObject, Runtime, System, Throwable}
    import java.util.concurrent.{Callable, Executors, ExecutorService}

    // Future の型をここだけで消す。タプルで包むのでプリミティブも同じ経路を通る。
    def submit(pool: ExecutorService, f: Unit -> a \ IO): (Unit -> a \ IO) \ IO =
        let task = pool.submit(new Callable[JObject] {
            def call(_this: Callable[JObject]): JObject \ IO = unchecked_cast((f(), ()) as JObject)
        });
        () -> {
            let (value, _) = unchecked_cast(LwjglLayer.valueOrThrow(task) as (a, Unit));
            value
        }

    /// 固定入力の描き出し用。更新は順番に行い、別のコマから変更されない値だけを返す。
    /// 描画は呼び出し元で行う。barrier のコマを描き終えるまで次の更新を始めない。
    // WhyNot: 実機の入力を先読みしない。更新は最大 2 コマ、組み立ては 1 コマ先まで進む。
    pub def renderFrames(frames: List[Int32], barrier: Int32 -> Bool,
                         update: Int32 -> a \ IO, build: (Int32, a) -> b \ IO,
                         draw: (Int32, Int64, b) -> Unit \ IO): Unit \ IO =
        if (List.length(frames) < 2 or Runtime.getRuntime().availableProcessors() < 3)
            List.forEach(i -> {
                let start = System.nanoTime();
                draw(i, start, build(i, update(i)))
            }, frames)
        else {
            let pool = Executors.newFixedThreadPool(2, LwjglLayer.taskThreads());
            // 更新が終わってから次を預ける。描画と更新は互いを待たない。
            let prepare = (i, rest, pending) -> {
                let snapshot = match pending {
                    case None => update(i)
                    case Some(take) => take()
                };
                let next = match rest {
                    case j :: _ if not barrier(i) => Some(submit(pool, () -> update(j)))
                    case _ => None
                };
                (build(i, snapshot), next)
            };
            try {
                discard List.foldLeft((state, i) -> {
                    let (remaining, queued) = state;
                    let rest = List.drop(1, remaining);
                    let start = System.nanoTime();
                    let (scene, pending) = match queued {
                        case None => prepare(i, rest, None)
                        case Some(take) => take()
                    };
                    let queuedNext = match (rest, pending) {
                        case (j :: tail, Some(_)) => Some(submit(pool, () -> prepare(j, tail, pending)))
                        case _ => None
                    };
                    draw(i, start, scene);
                    (rest, queuedNext)
                }, (frames, None), frames);
                ()
            } catch {
                case e: Throwable => { pool.close(); throw e }
            };
            pool.close()
        }
}
