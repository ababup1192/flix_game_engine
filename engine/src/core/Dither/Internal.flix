// Dither.Internal — GPU の描き手へ渡す Bayer 行列の表。ゲームが使うのは Dither.bayer4 / bayer8 / toLevels。

/// Dither の中身。ゲームからは呼ばない。
pub mod Dither.Internal {
    use Dither.bayer4Index

    /// 4×4 の Bayer 行列（行優先・0〜15）。GPU の描き手へ表として渡す時に使う。
    pub def bayer4Table(): List[Int32] =
        List.range(0, 16) |> List.map(i -> bayer4Index(Int32.remainder(i, 4), i / 4))
}
