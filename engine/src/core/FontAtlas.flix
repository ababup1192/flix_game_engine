// FontAtlas — フォントアトラス型定義
// STBTruetype で生成したフォントビットマップのメタデータを保持する

/// フォントアトラス: テクスチャ名 + グリフメトリクスマップ
pub type alias FontAtlas = {
    textureName = String,
    fontSize = Float64,
    textureSize = Float64,
    ascent = Float64,
    descent = Float64,
    lineGap = Float64,
    // effectRange = 字の外側に距離を持っている幅（字の大きさに対する割合）。縁・影・光はこの幅まで出せる。0 = 距離を持たない字。
    effectRange = Float64,
    glyphs = Map[Int32, TextLayout.GlyphMetrics]
}
