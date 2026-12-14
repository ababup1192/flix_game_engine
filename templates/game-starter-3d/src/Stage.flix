mod Stage {
    use fge::{Color}

    pub enum Ground {
        case Plaza
        case Floor(Color)
    }

    /// Floor は場所の高さを床面にそろえる。広場の段差や障害物は残さない。
    pub def ground(): Ground = Ground.Plaza

    /// 歩行とカメラはアバターを隠しても動く。
    pub def showHero(): Bool = true

    pub def titleYaw(seconds: Float64): Float64 = 0.12 * seconds - 0.5

    pub def sunDiscIntensity(): Float64 = 3.0

    pub def height(y: Float64): Float64 = match ground() {
        case Ground.Plaza => y
        case Ground.Floor(_) => 0.0
    }
}
