mod WaterKitExample {
    use Plugin.WaterKit
    use fge::{LoadProgress, Water3d}

    pub def load(): Result[String,WaterKit.Layer] \ Fs.FileRead + IO + LoadProgress =
        match WaterKit.load("assets/water",WaterKit.defaults()) {
            case Ok(assets) => WaterKit.build(assets,Water3d.profile())
            case Err(message) => Err(message)
        }
}
