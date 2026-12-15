/// ヘッダなしの ARGB8（ビッグエンディアン）。寸法の不一致を GPU へ渡す前に検出する。
pub mod RawTexture3d {
    import java.io.File
    import java.nio.file.Files
    import java.nio.ByteBuffer
    import java.lang.Throwable

    pub def read(path: String, width: Int32, height: Int32): Result[String, Vector[Int32]] \ IO =
        let file = new File(path);
        let bytes = Int32.toInt64(width) * Int32.toInt64(height) * 4i64;
        try {
            if (width <= 0 or height <= 0 or width > 16384 or height > 16384 or file.length() != bytes)
                Err("${path}: expected ${width} x ${height} ARGB8")
            else
                let buf = ByteBuffer.wrap(Files.readAllBytes(file.toPath()));
                Ok(Vector.range(0, width * height) |> Vector.map(_ -> buf.getInt()))
        } catch { case ex: Throwable => Err(ex.toString()) }

    pub def load(path: String, width: Int32, height: Int32): Result[String, Texture3d.Texture3d] \ IO =
        read(path, width, height) |> Result.flatMap(pixels -> Texture3d.fromArgb(width, height, pixels))

    /// 法線の alpha に変位を詰め、POM と通常の法線描画で同じテクスチャを共有する。
    pub def loadPbr(paths: {albedo = String, normal = String, arm = String, height = String}, w: Int32, h: Int32):
        Result[String, {albedo = Texture3d.Texture3d, normal = Texture3d.Texture3d, arm = Texture3d.Texture3d, height = Texture3d.Texture3d}] \ IO =
        forM (
            albedo <- load(paths#albedo, w, h);
            arm <- load(paths#arm, w, h);
            normals <- read(paths#normal, w, h);
            heights <- read(paths#height, w, h);
            heightMap <- Texture3d.fromArgb(w, h, heights);
            packed <- Texture3d.fromArgb(w, h, Vector.mapWithIndex((i, normal) ->
                Int32.bitwiseOr(Int32.bitwiseAnd(normal, 16777215), Int32.leftShift(Vector.get(i, heights), 24)), normals))
        ) yield {albedo = albedo, normal = packed, arm = arm, height = heightMap}
}
