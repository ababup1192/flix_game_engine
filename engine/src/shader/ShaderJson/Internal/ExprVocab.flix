// ShaderJson.Internal.ExprVocab — 式の関数と kind の JSON の対応（名前つき引数・既定値・座標を読む葉か）。
// 読み手（ExprLower）・書き手（ExprWriter）・正規形（ExprCanon）が同じ表を引く。
// WhyNot: 表を関数ごとのラムダの Map にしない — 大きなラムダの表を 1 つの式に書くと型検査が重い（計画の「重さ」）。

pub mod ShaderJson.Internal.ExprVocab {

    /// 名前つき引数の種類。Req は要る・Opt は JSON でも省ける（既定と同じなら出さない）・
    /// Always は JSON では要るが式では省ける（式の既定を JSON へ書く）・Maybe は省くと JSON の欄も無い。
    pub enum PKind with Eq {
        case ReqNum
        case OptNum(Float64)
        case AlwaysNum(Float64)
        case ReqInt
        case OptInt(Float64)
        case ReqVec
        case OptVec(Float64, Float64)
        case AlwaysVec(Float64, Float64)
        case ReqField
        case OptField(Float64)
        case MaybeField
        case AlwaysField(Float64)
        case ReqChoice(List[String])
        case AlwaysBool(Bool)
    }

    /// kind の JSON の名前つき引数（式の名前 = JSON の欄の名前）。of・座標・chan・name は入らない。
    pub def paramsOf(kind: String): List[(String, PKind)] = match kind {
        case "fbm"          => ("octaves", PKind.ReqInt) :: ("scale", PKind.ReqNum) :: ("seed", PKind.ReqInt) :: Nil
        case "fbmTile"      => ("octaves", PKind.OptInt(3.0)) :: ("scale", PKind.OptNum(4.0)) :: ("period", PKind.ReqVec) :: ("seed", PKind.OptInt(0.0)) :: Nil
        case "worley"       => ("scale", PKind.ReqNum) :: ("seed", PKind.ReqInt) :: ("out", PKind.ReqChoice("f1" :: "f2" :: "f2mf1" :: Nil)) :: Nil
        case "hash1"        => ("scale", PKind.OptNum(8.0)) :: ("seed", PKind.OptInt(0.0)) :: ("bucket", PKind.MaybeField) :: Nil
        case "hash2"        => ("scale", PKind.OptNum(8.0)) :: ("seed", PKind.OptInt(0.0)) :: ("bucket", PKind.MaybeField) :: Nil
        case "disk"         => ("cx", PKind.ReqNum) :: ("cy", PKind.ReqNum) :: ("radius", PKind.ReqNum) :: ("feather", PKind.ReqNum) :: Nil
        case "radial"       => centerParams()
        case "angle"        => centerParams()
        case "radialAspect" => List.append(centerParams(), ("aspect", PKind.OptNum(1.0)) :: Nil)
        case "scales"       => ("scale", PKind.ReqNum) :: ("stagger", PKind.OptNum(0.5)) :: Nil
        case "glints"       => blinkParams()
        case "sparkle"      => blinkParams()
        case "ripples"      => ("freq", PKind.ReqNum) :: ("amp", PKind.OptNum(0.1)) :: ("speed", PKind.OptNum(0.1)) :: ("seed", PKind.ReqInt) :: Nil
        case other          => xformParamsOf(other)
    }

    def xformParamsOf(kind: String): List[(String, PKind)] = match kind {
        case "warp"                 => ("amount", PKind.ReqNum) :: ("scale", PKind.ReqNum) :: ("seed", PKind.ReqInt) :: Nil
        case "rotate"               => List.append(centerParams(), ("turns", PKind.OptNum(0.0)) :: ("rate", PKind.OptNum(0.1)) :: Nil)
        case "swirl"                => List.append(centerParams(), ("strength", PKind.OptNum(0.3)) :: ("rate", PKind.OptNum(0.2)) :: Nil)
        case "snap"                 => ("cells", PKind.OptVec(8.0, 8.0)) :: Nil
        case "scaled"               => ("factor", PKind.ReqNum) :: ("scroll", PKind.AlwaysVec(0.0, 0.0)) :: Nil
        case "tile"                 => ("tiles", PKind.ReqVec) :: Nil
        case "shift"                => ("dx", PKind.ReqField) :: ("dy", PKind.ReqField) :: Nil
        case "at"                   => ("u", PKind.ReqField) :: ("v", PKind.ReqField) :: Nil
        case "triplanar"            => ("scale", PKind.OptNum(1.0)) :: ("sharpness", PKind.OptNum(4.0)) :: Nil
        case "time"                 => ("scale", PKind.AlwaysNum(1.0)) :: ("offset", PKind.AlwaysField(0.0)) :: Nil
        case "quantize"             => ("steps", PKind.OptInt(4.0)) :: Nil
        case "blur"                 => ("radius", PKind.OptVec(0.01, 0.01)) :: ("taps", PKind.OptInt(24.0)) :: ("amount", PKind.OptField(1.0)) :: Nil
        case "sceneColor"           => ("refraction", PKind.ReqNum) :: ("dx", PKind.ReqField) :: ("dy", PKind.ReqField) :: Nil
        case "sceneDepthDifference" => ("vertical", PKind.AlwaysBool(false)) :: Nil
        case _                      => Nil
    }

    def centerParams(): List[(String, PKind)] =
        ("cx", PKind.OptNum(0.5)) :: ("cy", PKind.OptNum(0.5)) :: Nil

    def blinkParams(): List[(String, PKind)] =
        ("scale", PKind.ReqNum) :: ("rate", PKind.OptNum(1.0)) :: ("density", PKind.OptNum(0.3)) :: ("seed", PKind.ReqInt) :: Nil

    /// 座標の引数を 1 つ目に取る葉（式の関数名 → kind）。hash2 と tex は成分を後ろに付ける。
    pub def leafKindOf(fname: String): Option[String] = match fname {
        case "fbm"          => Some("fbm")
        case "fbmTile"      => Some("fbmTile")
        case "worley"       => Some("worley")
        case "hash"         => Some("hash1")
        case "disk"         => Some("disk")
        case "radial"       => Some("radial")
        case "radialAspect" => Some("radialAspect")
        case "angle"        => Some("angle")
        case "scales"       => Some("scales")
        case "glints"       => Some("glints")
        case "ripples"      => Some("ripples")
        case "sparkle"      => Some("sparkle")
        case _              => None
    }

    /// kind → 式の関数名（葉と変換）。
    pub def funcOf(kind: String): String = match kind {
        case "hash1" => "hash"
        case "tile"  => "tiling"
        case other   => other
    }

    /// 座標を 1 つ目に取れる変換（第 1 引数が vec2 なら座標の形・数なら包む形）。
    pub def isChainXform(fname: String): Bool = match fname {
        case "warp"   => true
        case "rotate" => true
        case "swirl"  => true
        case "snap"   => true
        case _        => false
    }

    /// 式の 1 引数の関数 → math1 の op。
    pub def unaryOpOf(fname: String): Option[String] = match fname {
        case "sin"      => Some("sin")
        case "cos"      => Some("cos")
        case "abs"      => Some("abs")
        case "fract"    => Some("fract")
        case "floor"    => Some("floor")
        case "sqrt"     => Some("sqrt")
        case "log2"     => Some("log2")
        case "saturate" => Some("sat")
        case "oneMinus" => Some("oneMinus")
        case _          => None
    }

    /// math1 の op → 式の関数名（neg は前置きの `-`）。
    pub def unaryFuncOf(op: String): String = match op {
        case "sat" => "saturate"
        case other => other
    }

    /// vec2 の成分ごとに当ててよい 1 引数の関数。
    pub def isComponentWise(fname: String): Bool = match fname {
        case "sin"   => true
        case "cos"   => true
        case "abs"   => true
        case "fract" => true
        case "floor" => true
        case "sqrt"  => true
        case _       => false
    }

    /// 式の名前の表（近い名前を探す時に引く）。
    pub def knownFunctions(): List[String] =
        "sin" :: "cos" :: "abs" :: "fract" :: "floor" :: "sqrt" :: "log2" :: "pow" :: "min" :: "max" :: "step" ::
        "smoothstep" :: "mix" :: "clamp" :: "saturate" :: "vec2" :: "oneMinus" :: "blend" :: "quantize" ::
        "fbm" :: "fbmTile" :: "worley" :: "hash" :: "hash2" :: "warp" :: "rotate" :: "swirl" :: "snap" ::
        "scaled" :: "shift" :: "tiling" :: "at" :: "triplanar" :: "disk" :: "radial" :: "radialAspect" ::
        "angle" :: "scales" :: "glints" :: "ripples" :: "sparkle" :: "tex" :: "texSize" :: "blur" ::
        "nearest" :: "linear" :: "sceneColor" :: "sceneDepthDifference" :: "rgb" :: "gradient" :: "cosine" :: "time" ::
        ShaderJson.Internal.ExprSdf.names()

    /// 組み込みの名前（properties と shared に使えない）。
    pub def builtinNames(): List[String] =
        "uv" :: "time" :: "world" :: "normal" :: "positionOffset" :: "vertexColor" :: "rectSize" :: "param" ::
        "true" :: "false" :: Nil

    /// 式の誤りに出す近い名前（字の入れ替え・抜け・足し・置き換えを 1 回と数える）。
    pub def nearNames(name: String, candidates: List[String]): List[String] =
        let limit = if (String.length(name) <= 3) 1 else 2;
        candidates
            |> List.map(c -> (editDistance(name, c), c))
            |> List.filter(dc -> fst(dc) <= limit and snd(dc) != name)
            |> Sort.sortStableBy(fst)
            |> List.take(3)
            |> List.map(snd)

    /// 2 つの名前の間の手数（Damerau の制限版）。
    def editDistance(a: String, b: String): Int32 =
        let n = String.length(a);
        let m = String.length(b);
        let row0 = List.toVector(List.range(0, m + 1));
        distRows(a, b, n, m, 1, row0, row0)

    def distRows(a: String, b: String, n: Int32, m: Int32, i: Int32, prev2: Vector[Int32], prev: Vector[Int32]): Int32 =
        if (i > n) Vector.get(m, prev)
        else {
            let cur = distRow(a, b, m, i, prev2, prev, 1, i :: Nil);
            distRows(a, b, n, m, i + 1, prev, cur)
        }

    def distRow(a: String, b: String, m: Int32, i: Int32, prev2: Vector[Int32], prev: Vector[Int32],
                j: Int32, acc: List[Int32]): Vector[Int32] =
        if (j > m) List.toVector(List.reverse(acc))
        else {
            let ca = String.charAt(i - 1, a);
            let cb = String.charAt(j - 1, b);
            let cost = if (ca == cb) 0 else 1;
            let left = match acc { case x :: _ => x case Nil => 0 };
            let best = Int32.min(Int32.min(Vector.get(j, prev) + 1, left + 1), Vector.get(j - 1, prev) + cost);
            let swapped =
                if (i > 1 and j > 1 and ca == String.charAt(j - 2, b) and String.charAt(i - 2, a) == cb)
                    Int32.min(best, Vector.get(j - 2, prev2) + 1)
                else best;
            distRow(a, b, m, i, prev2, prev, j + 1, swapped :: acc)
        }

    /// kind の JSON の中で場（Field）を持つ欄。
    pub def fieldKeysOf(kind: String): List[String] = match kind {
        case "mix"        => "a" :: "b" :: Nil
        case "math2"      => "a" :: "b" :: Nil
        case "blend"      => "a" :: "b" :: "by" :: Nil
        case "shift"      => "dx" :: "dy" :: "of" :: Nil
        case "sceneColor" => "dx" :: "dy" :: Nil
        case "at"         => "u" :: "v" :: "of" :: Nil
        case "time"       => "offset" :: Nil
        case "hash1"      => "bucket" :: Nil
        case "hash2"      => "bucket" :: Nil
        case "blur"       => "amount" :: Nil
        case _            => if (hasOf(kind)) "of" :: Nil else Nil
    }

    /// shade の kind の JSON の中で場（Field）を持つ欄。
    pub def shadeFieldKeysOf(kind: String): List[String] =
        if (kind == "rgb") "r" :: "g" :: "b" :: Nil else "field" :: Nil

    def hasOf(kind: String): Bool = match kind {
        case "smoothstep" => true
        case "scaled"     => true
        case "warp"       => true
        case "swirl"      => true
        case "rotate"     => true
        case "quantize"   => true
        case "math1"      => true
        case "pow"        => true
        case "tile"       => true
        case "snap"       => true
        case "sampler"    => true
        case "triplanar"  => true
        case _            => false
    }

    /// 括り出しが kind の欄 key の中を見てよいか（座標を変える段の of・Sampler・blur の中は見ない。Ref は面の基準の uv で 1 回だけ評価されるため）。
    pub def hoistsInto(kind: String, key: String): Bool = match kind {
        case "sampler" => false
        case "blur"    => false
        case "shift"   => key != "of"
        case "at"      => key != "of"
        case _         => not (key == "of" and changesCoord(kind))
    }

    /// 中の場を読む座標を変える段。
    pub def changesCoord(kind: String): Bool = match kind {
        case "scaled"    => true
        case "tile"      => true
        case "shift"     => true
        case "at"        => true
        case "warp"      => true
        case "rotate"    => true
        case "swirl"     => true
        case "snap"      => true
        case "triplanar" => true
        case _           => false
    }

    /// 括り出しの答え（_s数字）の名前か。
    pub def isGeneratedName(name: String): Bool =
        String.length(name) > 2 and String.startsWith({ prefix = "_s" }, name) and String.forAll(Char.isAsciiDigit, String.drop(2, name))

}
