// GL と WebGPU が共用するフレーム、計測口、フォントの管理。
mod RenderPaint {
    /// 1 コマの描く命令（画面へのコマ。リサイズで描き直す時・注釈のスクショも同じ物を使う）。
    pub type alias Frame = {
        sprites = List[GameEngine.Drawable],
        tileMaps = List[GameEngine.TileMapRenderCmd],
        polygons = List[GameEngine.PolygonRenderCmd],
        staticLayers = List[GameEngine.StaticLayerCmd],
        surfaces = List[DrawCmd.SurfaceRenderCmd],
        multiMeshes = List[DrawCmd.MultiMesh2dRenderCmd],
        scenes = List[Scene3d.RenderCmd],
        // design の外（レターボックス・ピラーボックス）へ広げて塗る絵の名前（Platform.Draw2d.fillLetterbox。無ければ余りは黒）。
        letterbox = Option[String]
    }

    /// GPU の時間を測る口。measure(name, f) = f の中の GL の仕事の時間を描き先 name の分として測る（測るコマを間引いてよい）・
    /// endFrame() = 画面のコマの終わりに、最後に結果を読めたコマの GPU の時間（まだ無ければ None）。
    /// takeSamples() = 前に呼んでから読めたコマの時間（古い順。FrameStats の行が中央値を出す）。
    /// 3D の描き手と同じく作る側が渡す（測る GL の関数は GL 3.3 と WebGL2 で持ち方が違う）。
    pub type alias FrameTimer = {
        measure = (String, Unit -> Unit \ IO) -> Unit \ IO,
        endFrame = Unit -> Option[{ gpuNs = Int64, passes = List[(String, Int64)] }] \ IO,
        takeSamples = Unit -> List[{ gpuNs = Int64, passes = List[(String, Int64)] }] \ IO
    }

    /// 測らない口（f をそのまま呼び、時間は出さない）。
    pub def noFrameTimer(): FrameTimer =
        { measure = (_, f) -> f(), endFrame = () -> checked_ecast(None), takeSamples = () -> checked_ecast(Nil) }

    /// 空のコマ。
    pub def emptyFrame(): Frame =
        { sprites = Nil, tileMaps = Nil, polygons = Nil, staticLayers = Nil, surfaces = Nil, multiMeshes = Nil, scenes = Nil, letterbox = None }

    /// 読み込んだフォントの引き口（getFontAtlas・ensureGlyphs の中身）。アトラスは実行中に育つので可変で持つ。
    /// atlases = 名前 → アトラス（組み込みフォントを含む）、grow = テクスチャ名の字を足す、missing = 知らせたフォント名。
    pub type alias Fonts = {
        atlases = Ref[Map[String, FontAtlas], Global],
        grow = (FontAtlas, Set[Int32]) -> FontAtlas \ IO,
        missing = Ref[Set[String], Global]
    }

    /// Game.getFontAtlas の中身。名前が合わないだけでゲームが落ちるより、組み込みフォントで出す方がまし。
    /// ただし黙って既定へ落ちると打ち間違いに気付けないので、名前ごとに 1 度だけ知らせる。
    pub def fontAtlas(fonts: Fonts, name: String): FontAtlas \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(name, Ref.get(fonts#atlases)) {
            case Some(atlas) => atlas
            case None =>
                let warned = Ref.get(fonts#missing);
                if (not Set.memberOf(name, warned)) {
                    println("[engine] フォント '${name}' は project.json にありません"
                        + "（組み込みフォントで代用します）");
                    Ref.put(Set.insert(name, warned), fonts#missing)
                } else ();
                // WhyNot: BootFont.atlas() を毎回呼ばない — 字の表を毎コマ解き直し、名前の合わないゲームの 1 コマに約 0.08 ms 乗る（読み込みで控えた物を引く）。
                match Map.get(BootFont.name(), Ref.get(fonts#atlases)) {
                    case Some(boot) => boot
                    case None       => BootFont.atlas()
                }
        }
    }

    /// Game.ensureGlyphs の中身。起動時に用意しなかった字を出そうとした。いま作って足す（無ければ何も起きない）。
    pub def ensureGlyphs(fonts: Fonts, textureName: String, codepoints: Set[Int32]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let atlases = Ref.get(fonts#atlases);
        match atlases |> Map.findLeft((_n, a) -> a#textureName == textureName) {
            case None         => ()
            case Some((n, a)) =>
                let grow = fonts#grow;
                Ref.put(Map.insert(n, grow(a, codepoints), atlases), fonts#atlases)
        }
    }
}
