mod WebMain {
    use fge::{Platform, Sort, WebLayer, WebFs}
    import fge.web.Browser

    def knob(key: String, fallback: Int32, pairs: List[String]): Int32 = match pairs {
        case k :: value :: rest =>
            if (key == k) Int32.fromString(value) |> Option.getWithDefault(fallback)
            else knob(key, fallback, rest)
        case _ => fallback
    }

    def report(n: Int32, times: List[Float64]): Unit \ IO =
        let frames = List.length(times);
        let sorted = Sort.sortStable(times) |> List.toVector;
        let at = q -> Vector.get((frames * q - 1) / 100, sorted);
        let mean = List.foldLeft((acc, dt) -> acc + dt, 0.0, times) / Int32.toFloat64(frames);
        let slow = List.count(t -> t > 25.0, times);
        Browser.log("[bench] result {\"bench\":\"tomori\",\"n\":${n},\"frames\":${frames},\"frame_avg\":${mean},\"frame_p50\":${at(50)},\"frame_p95\":${at(95)},\"frame_p99\":${at(99)},\"frame_max\":${at(100)},\"over25\":${slow}}");
        Browser.log("[bench] done")

    def measure(draw: Int32 -> Unit \ ef, n: Int32, frames: Int32, i: Int32, times: List[Float64]): Unit \ ef + IO + Platform.Window =
        if (i == frames) report(n, times)
        else {
            if (i == 0) Browser.log("[bench] begin") else ();
            let start = Browser.now();
            Platform.Window.pollEvents();
            draw(Int32.max(0, i));
            Platform.Window.presentFrame();
            let dt = Browser.now() - start;
            measure(draw, n, frames, i + 1, if (i < 0) times else dt :: times)
        }

    pub def main(): Unit \ IO =
        let pairs = Array.toList(Browser.queryPairs());
        let n = knob("n", 12329, pairs);
        let frames = knob("frames", 300, pairs);
        run {
            let all = readSeeds("lights");
            if (n < 1 or n > Vector.length(all) or frames < 1 or frames > 600) bug!("invalid TOMORI n or frames")
            else {
                let seeds = Vector.slice(start = 0, end = n, all);
                let fixed = lanterns(seeds);
                measure(i -> submit(fixed, seeds, i), Vector.length(seeds), frames, -90, Nil)
            }
        } with WebLayer.withProject3d(".")
          with WebFs.runFileRead
          with WebFs.runFileWrite
}
