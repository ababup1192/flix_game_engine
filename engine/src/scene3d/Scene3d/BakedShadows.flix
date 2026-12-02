// Scene3d.BakedShadows — ベイクした影（Scene3d.BakedShadows の型）を素材のファイルから読む口。書くのは engine_tools の ShadowmaskBake.bake。

pub mod Scene3d.BakedShadows {
    use IoError.IoError
    use IoError.ErrorKind

    /// path の JSON（ShadowmaskBake.bake が書いた物）と、その JSON と同じフォルダの絵（JSON の images の PNG）を読む。読み込み（ループの前）で 1 回呼ぶ。
    /// ファイルが無いのは正常系で、何も知らせずに None（影の地図だけで描く）。有るのに読めない・壊れている・版が違う・絵が足りない時は None で続けて 1 行知らせる。
    pub def load(path: String): Option[Scene3d.BakedShadows] \ Fs.FileRead + IO + LoadProgress =
        match run { Fs.ReadFile.read(path) } with Fs.ReadFile.runWithFileRead {
            case Err(IoError(ErrorKind.NotFound, _)) => None
            case Err(error) => Log.fellBackThen("shadowmask", path, "影の地図だけ", "ファイルを読めません（${error}）", None)
            case Ok(text)   =>
                let images = match Scene3d.Internal.Baked.imagesOf(text) {
                    case Nil   => Ok(Nil)
                    case names =>
                        let decoder = LoadProgress.imageDecoder();
                        names |> List.map(name -> {
                            let at = folderOf(path) + name;
                            match Fs.FileRead.readBytes(at) {
                                case Err(error) => Err("${at} を読めません（${error}）")
                                case Ok(bytes)  => Texture3d.decodeAtUsing(decoder, at, bytes)
                            }
                        }) |> List.sequence
                };
                match images |> Result.flatMap(textures -> Scene3d.Internal.Baked.parse(text, textures)) {
                    case Ok(b)    => Some(b)
                    case Err(why) => Log.fellBackThen("shadowmask", path, "影の地図だけ", why, None)
                }
        }

    /// path のフォルダ（末尾の / まで。フォルダの無い名前は ""）。
    def folderOf(path: String): String = match String.indexOfRight(substr = "/", path) {
        case Some(i) => String.takeLeft(i + 1, path)
        case None    => ""
    }
}
