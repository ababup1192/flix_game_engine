// 3Dスターターでは src/Scenery.flix の build で DaylightExample.build(time, sunColor, ambient) :: Nil を返す。
// time は Plugin.Daylight.Time.Dawn または Plugin.Daylight.Time.Day。空がある場合はその空を保持する。
mod DaylightExample {
    use Plugin.Daylight
    use fge::{Color, Scene3d}

    pub def build(time: Daylight.Time, sunColor: Color, ambient: Color): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        let base = Daylight.preset(time);
        Daylight.lighting({ tint = sunColor, ambient = ambient | base })
}
