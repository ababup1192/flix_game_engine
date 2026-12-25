// Num — 数の小さな道具。0〜1 に収める・小数部だけ残す・周期で折り返す・平方根と三角関数。
//
// どれも 1 行で書けるが、書き方が少しずつ違うと結果も少しずつ違う
// （折り返しは負の値の扱いで割れる）。同じ答えを全員が使えるよう 1 箇所に置く。
// engine（契約層）にあるので、フロント・バックエンド・工具箱・ゲームのどこからでも呼べる。
pub mod Num {
    import java.lang.Math

    /// 0 以上 1 以下に収める。濃さ・進み具合・混ぜ具合など「0〜1 のはずの値」を
    /// 計算した直後に通す。
    pub def clamp01(x: Float64): Float64 =
        Float64.max(0.0, Float64.min(1.0, x))

    /// 中心 0 → 縁 1 の距離 t を濃さ 0..1 へ写す減衰（x = 1−t を 0..1 に収めて x²(3−2x)）。
    /// t=0 で 1・t=1 で 0 になり、両端の傾きが 0 なので縁が急な切り替わりに見えない
    /// （直線減衰だと縁の傾きが残り、正方形の輪郭が見えてしまう）。
    /// 0 → 1 に上がる lo/hi つきの smoothstep とは向きが逆なので、その名前は使わない。
    pub def smoothFalloff(t: Float64): Float64 =
        let x = clamp01(1.0 - t);
        x * x * (3.0 - 2.0 * x)

    /// lo 以上 hi 以下に収める。lo > hi のときは lo を返す（範囲が無いので下端に丸める）。
    pub def clamp(lo: Float64, hi: Float64, x: Float64): Float64 =
        Float64.max(lo, Float64.min(hi, x))

    /// 整数版の clamp。lo > hi のときは lo を返す（clamp と同じ）。
    /// Flix 標準の `Int32.clamp` は pub でなく呼べないので、こちらを使う。
    pub def clampInt(lo: Int32, hi: Int32, x: Int32): Int32 =
        Int32.max(lo, Int32.min(hi, x))

    /// 小数部だけを残す（1.25 → 0.25）。負でも 0 以上 1 未満になる（-0.25 → 0.75）ので、
    /// 歩行の位相・明滅・繰り返す模様がどちら向きに進んでも途切れない。
    pub def fract(x: Float64): Float64 =
        x - Float64.floor(x)

    /// 0 以上 period 未満へ折り返す。画面の端から端へ回り込む物（流れる雲・スクロールする床・
    /// 繰り返すアニメの時刻）に使う。period が 0 以下なら折り返しようがないのでそのまま返す。
    /// x/period の丸めが商を 1 つ繰り上げると微小な負が漏れる（wrapTo(0.1, 1.7) など）ので、
    /// 0 未満は 1 周期戻して「0 以上」を守る — 時刻に使うと -ε が「-1 時」に化けるため。
    pub def wrapTo(period: Float64, x: Float64): Float64 =
        if (period <= 0.0 or not Float64.isFinite(period)) x
        else {
            let f = x - period * Float64.floor(x / period);
            if (f < 0.0) f + period else f
        }

    /// 角（ラジアン）を −π 以上 π 未満へ折り返す。
    // WhyNot: a − τ·floor((a + π) / τ) と書かない — 大きい角の丸めで −π を割る値が漏れる。
    pub def wrapAngle(a: Float64): Float64 =
        let r = wrapTo(tau(), a + pi()) - pi();
        if (r >= pi()) 0.0 - pi() else r

    /// 角 a から b への近い側の回り（ラジアン。−π 以上 π 未満）。a + angleDelta(a, b) は b と同じ向き。
    pub def angleDelta(a: Float64, b: Float64): Float64 = wrapAngle(b - a)

    /// a と b の間を t（0〜1）で混ぜる。範囲外の t は伸ばしたまま（外挿）— 収めたいなら
    /// clamp01 を通してから渡す。
    pub def lerp(a: Float64, b: Float64, t: Float64): Float64 =
        a + (b - a) * t

    /// 床へ丸めて Int32 に落とす（-1.5 → -2）。ゼロ向き切り捨てではない — 負の座標でも
    /// マスの並びが 0 の両側で揃う。Int32 に収まらない大きさは 0（画面・マス目の範囲では
    /// 起きない）。
    pub def floorInt(x: Float64): Int32 =
        let f = Float64.floor(x);
        if (f >= -2147483648.0 and f <= 2147483647.0) Float64.truncateToInt32(f) else 0

    /// 最も近い整数へ丸めて Int32 に落とす（0.5 は上へ）。負でも床基準（-1.5 → -1）。
    pub def roundInt(x: Float64): Int32 =
        floorInt(x + 0.5)

    /// 平方根。負の数は NaN（Java の Math.sqrt と同じ）。
    // WhyNot: Flix の標準の Float64 に置かない物を自前で包む — 標準に sqrt・sin・cos・atan2・asin・log が無い（0.78。pow と exp は Float64 にある）。
    pub def sqrt(x: Float64): Float64 =
        unchecked_cast(Math.sqrt(x) as _ \ {})

    /// sin（角はラジアン）。
    pub def sin(x: Float64): Float64 =
        unchecked_cast(Math.sin(x) as _ \ {})

    /// cos（角はラジアン）。
    pub def cos(x: Float64): Float64 =
        unchecked_cast(Math.cos(x) as _ \ {})

    /// 点 (x, y) の向きの角（ラジアン・−π〜π）。引数は y が先（Java の Math.atan2 と同じ）。
    pub def atan2(y: Float64, x: Float64): Float64 =
        unchecked_cast(Math.atan2(y, x) as _ \ {})

    /// asin（答えはラジアン・−π/2〜π/2。−1〜1 の外は NaN）。
    pub def asin(x: Float64): Float64 =
        unchecked_cast(Math.asin(x) as _ \ {})

    /// 自然対数。0 は −∞・負の数は NaN（Java の Math.log と同じ）。
    pub def log(x: Float64): Float64 =
        unchecked_cast(Math.log(x) as _ \ {})

    /// 1 周ぶんの角（2π）。円周に点を置く計算の共通の源。
    pub def tau(): Float64 = 6.283185307179586

    /// 円周率（値の源は tau — 2 で割るのは倍精度で正確）。
    pub def pi(): Float64 = tau() / 2.0
}
