// RenderAsset — 描画アセットの型エイリアス
//
// shape は engine の GameEngine.TextureEntry / TextureInfo / ... と完全一致させる。
// Flix の record 構造的型付けにより、engine 側の同型の値とそのまま相互変換可能。

pub mod RenderAsset {

    /// テクスチャマニフェスト 1 エントリ
    pub type alias TextureEntry = { name = String, path = String, hasAlpha = Bool }

    /// テクスチャ情報: GPU ハンドル ID + 元画像サイズ (Float64)
    pub type alias TextureInfo = { id = GpuHandle.TextureId, width = Float64, height = Float64 }

    /// 論理名 → TextureInfo
    pub type alias TextureRegistry = Map[String, TextureInfo]

    /// フォントマニフェスト 1 エントリ。effectRange は字の外側に影・光・縁を描ける幅（字の大きさに対する割合）。None は既定の幅
    pub type alias FontEntry = { name = String, path = String, fontSize = Float64, effectRange = Option[Float64], antialias = Bool }

    /// サウンドマニフェスト 1 エントリ。looping = true でループ再生
    pub type alias AudioEntry = { name = String, path = String, looping = Bool }

    /// 論理名 → OpenAL ソース ID
    pub type alias AudioRegistry = Map[String, Int32]

}
