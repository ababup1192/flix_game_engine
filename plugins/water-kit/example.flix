// assets/water に格子を生成し、初期化時に WaterKitExample.load() の Ok の値を保存する。
// 毎フレーム、保存した値と水面を追加する前のシーンを Plugin.WaterKit.frame に渡す。
mod WaterKitExample {
    use Plugin.WaterKit
    use fge::{LoadProgress, Water3d}

    pub def load(): Result[String,WaterKit.Layer] \ Fs.FileRead + IO + LoadProgress =
        match WaterKit.load("assets/water",WaterKit.defaults()) {
            case Ok(assets) => WaterKit.build(assets,Water3d.profile())
            case Err(message) => Err(message)
        }
}
