// ブラウザ版の入口（bin/fge export-web だけが組む・make bench-web BENCH=physics3d）。PC と同じ場面を流し、結果を console へ "[bench] result {…}" で出す
// （bench/common/bench-overlay.js が拾って window.__bench に置き、bin/fge web-bench が取る）。コマは回さない。
// 重さは測らない（全部流すと頁が固まる）。小さい場面の指紋が PC と同じになるはず（JVM と wasm の決定性）。
mod WebMain {
    import fge.web.Browser

    pub def main(): Unit \ IO =
        let isFull = List.exists(p -> p == "full", Array.toList(Browser.queryPairs()));
        if (isFull) {
            let emit = line -> Browser.log(String.replace(src = "[bench] interval ", dst = "[bench] result ", line));
            PhysicsBench.runAll({ now = () -> Browser.now(), emit = emit }, 2)
        } else {
            PhysicsBench.runSmall({ now = () -> Browser.now(), emit = line -> Browser.log(line) })
        }
}
