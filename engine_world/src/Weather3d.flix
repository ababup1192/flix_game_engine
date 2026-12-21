/// ゲームの時計で更新し、同じフレームの照明、植生、ComputeGrid に渡す気象条件。
pub mod Weather3d {
    pub enum Style with Eq {
        case Photoreal, Cinematic, Anime, Stylized, Faceted, Pixel
    }

    pub enum Quality with Eq {
        case High, Fast
    }

    /// wind と travel は地面の XZ。単位は m/s と m。cloud と humidity は 0〜1。
    pub type alias Weather = {
        wind = Vec2.Vec2, travel = Vec2.Vec2, cloud = Float64, humidity = Float64,
        celsius = Float64, sun = Vec3.Vec3, power = Float64
    }

    /// 草の接触位置と半径（m）。strength は 0〜1。
    pub type alias Contact = { center = Vec2.Vec2, radius = Float64, strength = Float64 }

    /// シーンで共有する天候と別に、材質ごとに選べる設定。
    pub type alias Settings = {
        style = Style, quality = Quality, exposure = Float64, contact = Option[Contact],
        heat = Float64, viscosity = Float64, ior = Float64, dispersion = Float64
    }

    pub def defaults(): Weather =
        { wind = { x = 3.0, y = 0.5 }, travel = { x = 0.0, y = 0.0 },
          cloud = 0.5, humidity = 0.45, celsius = 20.0,
          sun = { x = 0.36, y = 0.12, z = 0.925 }, power = 1.0 }

    pub def settings(): Settings =
        { style = Style.Photoreal, quality = Quality.High, exposure = 1.0, contact = None,
          heat = 1.0, viscosity = 0.5, ior = 1.52, dispersion = 0.012 }

    /// 一日の進みは 0〜1。東の向きを +X から +Z へ回す角度はラジアン。
    pub def withDaylight(day: Float64, heading: Float64, w: Weather): Weather =
        let s = Daylight.sunAt(day);
        let direction = { x = s#east * Num.cos(heading), y = s#height, z = s#east * Num.sin(heading) };
        { sun = direction, power = Num.clamp01(6.0 * s#height) | w }

    /// 風速を変えても、それまでに運ばれた距離は変えない。delta は秒。
    pub def advance(delta: Float64, w: Weather): Weather =
        { travel = Vec2.add(w#travel, Vec2.mul(w#wind, delta)) | w }

    /// Scene3d の平行光源は光が進む向き、空のシェーダーは太陽を見る向き。
    pub def lightOf(w: Weather): Scene3d.DirectionalLight =
        { intensity = Num.clamp(0.0, 2.0, w#power) | Scene3d.directionalLight(Vec3.mul(w#sun, -1.0)) }

    /// 既存の草や葉の材質に Scene3d.withWind で設定する。
    pub def windOf(w: Weather, weight: Scene3d.WindWeight): Scene3d.Wind =
        let speed = Vec2.length(w#wind);
        { direction = w#wind, strength = 0.4 * Num.clamp01(speed / 10.0),
          frequency = speed / 6.0, wavelength = 6.0, weight = weight }

    /// ベースの水質と流速、反射の設定を残し、風によるさざ波と直射光の強さだけを変える。
    pub def waterFor(w: Weather, s: Settings, base: Water3d.Profile): Water3d.Profile =
        let style = match s#style {
            case Style.Photoreal => Water3d.Style.Photoreal
            case Style.Cinematic => Water3d.Style.Cinematic
            case Style.Anime => Water3d.Style.Toon
            case Style.Stylized => Water3d.Style.Stylized
            case Style.Faceted => Water3d.Style.LowPoly
            case Style.Pixel => Water3d.Style.Pixel
        };
        let breeze = Num.clamp01(Vec2.length(w#wind) / 10.0);
        let direct = Num.clamp(0.0, 2.0, w#power) * (1.0 - 0.74 * Num.clamp01(w#cloud));
        { style = style, ripples = base#ripples * (0.5 + breeze), glints = base#glints * direct | base }

    /// 任意のメッシュ向け。厚み（m）は材質ごとの近似値。画面上の歪みは 1 m あたりの UV 変位。
    pub def glassFor(w: Weather, s: Settings, thickness: Float64, distortion: Float64, base: Surface3d.Settings): Scene3d.Material3d =
        let i = Num.clamp(1.0, 2.4, s#ior);
        let shift = Float64.max(0.0, thickness) * distortion * (1.0 - 1.0 / i);
        let layer = Surface3d.Layer.Glass({ ior = i, distortion = shift });
        Surface3d.material({ layer = layer, light = w#sun | base })

    /// 溶岩と火の粉と同じ冷却量を周囲の照明に使う。
    pub def heatLight(w: Weather, s: Settings, center: Vec3.Vec3, radius: Float64): Scene3d.PointLight =
        let chill = 0.08 * Num.clamp01(w#humidity) + 0.035 * Num.clamp01(Vec2.length(w#wind) / 5.0)
                    + 0.035 * Num.clamp(-1.0, 1.0, (22.0 - w#celsius) / 40.0);
        let heat = Num.clamp01(Num.clamp01(s#heat) * (1.0 - chill));
        { color = Color.rgb(1.0, 0.25 + 0.39 * heat, 0.09), intensity = 4.0 * heat * heat |
            Scene3d.pointLight(center, Float64.max(0.001, radius)) }

    pub type alias Ember = { position = Vec3.Vec3, velocity = Vec3.Vec3, life = Float64 }

    /// 3D の火の粉を秒単位で更新。地面の高さはゲームが地形から与える。地面か寿命で消える。
    pub def advanceEmber(delta: Float64, ground: Float64, w: Weather, s: Settings, e: Ember): Option[Ember] =
        let dt = Float64.max(0.0, delta);
        let drag = 1.0 - 1.0 / (1.0 + dt * (1.5 + Num.clamp01(w#humidity)));
        let heat = Num.clamp01(s#heat);
        let v = e#velocity;
        let velocity = Vec3.v3(Num.lerp(v#x, w#wind#x, drag),
            Num.lerp(v#y, 4.0 * heat - 2.0, drag), Num.lerp(v#z, w#wind#y, drag));
        let p = Vec3.add(e#position, Vec3.mul(velocity, dt));
        let life = e#life - dt * (1.0 + Num.clamp01(w#humidity) * 0.5);
        if (life <= 0.0 or p#y <= ground) None
        else Some({ position = p, velocity = velocity, life = life })

    def styleId(s: Style): Float64 = match s {
        case Style.Photoreal => 0.0
        case Style.Cinematic => 1.0
        case Style.Anime => 2.0
        case Style.Stylized => 3.0
        case Style.Faceted => 4.0
        case Style.Pixel => 5.0
    }

    /// tools/fields/common.wgsl の FieldFrame。先頭が 0 の未設定と無風を区別する。
    pub def inputsOf(w: Weather, s: Settings): Vector[Float64] =
        let c = Option.getWithDefault({ center = { x = 0.0, y = 0.0 }, radius = 0.0, strength = 0.0 }, s#contact);
        Vector#{
            1.0, styleId(s#style), if (s#quality == Quality.Fast) 1.0 else 0.0, s#exposure,
            w#wind#x, w#wind#y, w#travel#x, w#travel#y,
            w#sun#x, w#sun#y, w#sun#z, w#power,
            w#cloud, w#humidity, w#celsius, 0.0,
            c#center#x, c#center#y, c#radius, c#strength,
            s#heat, s#viscosity, s#ior, s#dispersion
        }

    /// tools/fields の格子専用。追加 uniform はすべて置き換える。
    pub def withWeather(w: Weather, s: Settings, t: Texture3d.Texture3d): Result[String, Texture3d.Texture3d] =
        Texture3d.withGridInputs(inputsOf(w, s), t)
}
