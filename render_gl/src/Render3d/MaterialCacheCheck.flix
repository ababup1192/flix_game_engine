// Render3d.MaterialCacheCheck — 材質のプログラムの表（GL の Render3d.Material・WebGPU の Render3d.WebGpuMaterials）が、
// 鍵（Render3d.ProgramKey.materialKey・最後は MaterialFields#shaderHash）で引き当てた entry を使ってよいかを確かめる。
// 参照の控え（known）が合えば木を比べず、合わなければ ShaderGen.eqMaterial で木を比べる。外れたら呼ぶ側が組み直す。
mod Render3d.MaterialCacheCheck {

    /// 同じプログラムを生むと確かめた材質の参照（spec・emission・metallicRoughnessShade の組）。
    pub type alias KnownRef = (ShaderDoc.Spec, Option[ShaderDoc.Shade], Option[ShaderDoc.Shade])

    /// 組んだ時の材質の木（spec・emission・metallicRoughness = 材質の metallicRoughnessShade）と、
    /// known = 同じプログラムを生むと確かめた材質の参照（最近使った順・knownLimit() 個まで）。
    pub type alias Built = { spec = ShaderDoc.Spec, emission = Option[ShaderDoc.Shade], metallicRoughness = Option[ShaderDoc.Shade], known = List[KnownRef] }

    /// 直前と同じ材質なら参照の並びもキャッシュの木も更新不要。
    pub def isMostRecent(built: Built, m: Scene3d.MaterialFields): Bool =
        match built#known {
            case k :: _ => isSameRef(m, k)
            case Nil    => false
        }

    /// 材質 m から組んだ entry の木と、最初の参照の控え。
    pub def makeBuilt(m: Scene3d.MaterialFields): Built =
        { spec = m#spec, emission = m#emission, metallicRoughness = m#metallicRoughnessShade, known = refOf(m) :: Nil }

    /// verify の答え。Known = 同じと確かめた参照だった・SameTree = 知らない参照だったが木が同じだった（木を比べた）・Differs = 木が違う。
    /// Known と SameTree は m の参照を頭にした built を持つ。
    pub enum Verdict {
        case Known(Built)
        case SameTree(Built)
        case Differs
    }

    /// 鍵で引き当てた built を材質 m に使ってよいか（Differs なら呼ぶ側が組み直す）。
    pub def verify(built: Built, m: Scene3d.MaterialFields): Verdict =
        match knownAfterHit(m, built#known) {
            case Some(known)                    => Verdict.Known({ known = known | built })
            case None if isSameTree(built, m)   => Verdict.SameTree({ known = List.take(knownLimit(), refOf(m) :: built#known) | built })
            case None                           => Verdict.Differs
        }

    /// verify の、使ってよいなら m の参照を頭にした built・違えば None の形。
    pub def verifyHit(built: Built, m: Scene3d.MaterialFields): Option[Built] =
        match verify(built, m) {
            case Verdict.Known(b)    => Some(b)
            case Verdict.SameTree(b) => Some(b)
            case Verdict.Differs     => None
        }

    def refOf(m: Scene3d.MaterialFields): KnownRef = (m#spec, m#emission, m#metallicRoughnessShade)

    def isSameTree(built: Built, m: Scene3d.MaterialFields): Bool =
        ShaderGen.eqMaterial(built#spec, built#emission, built#metallicRoughness, m#spec, m#emission, m#metallicRoughnessShade)

    /// m の参照が known にあれば、それを頭へ動かした known（頭なら並べ直さない）。無ければ None。
    def knownAfterHit(m: Scene3d.MaterialFields, known: List[KnownRef]): Option[List[KnownRef]] =
        match known {
            case k :: _ if isSameRef(m, k) => Some(known)
            case _                         =>
                let (hit, rest) = List.partition(isSameRef(m), known);
                if (List.isEmpty(hit)) None else Some(List.append(hit, rest))
        }

    def isSameRef(m: Scene3d.MaterialFields, k: KnownRef): Bool =
        let (spec, emission, metallicRoughness) = k;
        ShaderGen.isSameSpec(spec, m#spec) and ShaderGen.isSameEmission(emission, m#emission) and ShaderGen.isSameEmission(metallicRoughness, m#metallicRoughnessShade)

    /// 鍵ごとに覚えておく、同じと確かめた材質の参照の数。
    // WhyNot: 最後に来た 1 つだけを覚えない — 同じプログラムを使う別の材質（絵の名前だけ違う物）が交互に来ると、1 つごとに木を比べ直す。
    // WhyNot: 数を限らずに覚えない — 毎コマ材質を作り直すゲームでは、古い材質を持ち続けて増え続ける。
    def knownLimit(): Int32 = 8
}
