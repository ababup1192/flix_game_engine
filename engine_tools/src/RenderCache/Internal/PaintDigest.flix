// RenderCache.Internal.PaintDigest — 描き出しのキャッシュの鍵に入れる、塗る道（engine と engine_tools のソース）の指紋の作り方（純粋）。
// ゲームからは呼ばない（RenderCache の中身。fpkg を開いて渡すのは RenderCache）。
pub mod RenderCache.Internal.PaintDigest {
    import java.lang.{String => JString}
    import java.security.MessageDigest
    import java.util.HexFormat

    /// 塗る道のソースか（純粋）。fpkg の中の engine と engine_tools のソースと、画素に効くネイティブの版を持つ flix.toml。
    pub def isPaintEntry(name: String): Bool =
        name == "flix.toml" or
            ((String.startsWith(prefix = "src/engine/", name) or String.startsWith(prefix = "src/engine_tools/", name))
                and String.endsWith(suffix = ".flix", name))

    /// flix.toml の [mvn-dependencies] の行だけ（純粋）。画像を読む lwjgl-stb と WebGPU（Dawn）の版が入る。
    // WhyNot: flix.toml を丸ごと畳まない — 版の字と、描き出しに効かない GL の jar の鍵（fge-gl-…）が毎回変わり、鍵が毎回変わる。
    pub def mvnDependenciesOf(toml: String): String =
        TextSplit.lines(toml)
            |> List.map(String.trim)
            |> List.dropWhile(line -> line != "[mvn-dependencies]")
            |> List.drop(1)
            |> List.takeWhile(line -> not String.startsWith(prefix = "[", line))
            |> List.filter(line -> not String.isEmpty(line) and not String.startsWith(prefix = "#", line))
            |> String.intercalate("\n")

    /// fpkg の中身（名前とバイト列）から塗る道の指紋を作る。名前順に畳むので並びに依らない。
    pub def paintDigestOf(entries: List[(String, Array[Int8, Static])]): String \ IO =
        let md = MessageDigest.getInstance("SHA-256");
        md.update("fge-paint-source/2".getBytes("UTF-8"));
        Sort.sortStableBy(fst, List.filter(e -> isPaintEntry(fst(e)), entries)) |> List.forEach(e -> {
            let (name, raw) = e;
            let bytes = if (name == "flix.toml") mvnDependenciesOf(new JString(raw, "UTF-8")).getBytes("UTF-8") else raw;
            md.update("${name}\n${Int32.toString(Array.length(bytes))}\n".getBytes("UTF-8"));
            md.update(bytes)
        });
        HexFormat.of().formatHex(md.digest())
}
