// Planner の再利用判定。色と影の配置、MultiMesh で共通の描画条件を使う。
// カメラの可視判定・現在の姿勢・フレーム内の材質番号は毎回更新する。
pub mod Render3d.ScenePlan.Reuse {
    import java.lang.Object
    use Render3d.{DrawMode, MeshDraw}
    use Render3d.ProgramKey.{ProgramKind, ShaderVariant}
    use Render3d.ScenePlan.SpanOrder.SpanLayout

    pub type alias MaterialRequest = (Scene3d.MaterialFields, ProgramKind)
    pub type alias Placement = { surface = Option[MaterialRequest], handle = Int32, key = Int32, texture = Int32, needsUv = Bool }
    pub enum ReflectionPolicy with Eq { case UseMaterial, EnvironmentOnly }

    // テストの Rebuild では配置と MultiMesh の両方で読み書きを止める。
    // Static の昇格・材質の同一性の検証・GPU 資源の寿命は変えない。
    pub enum ReuseMode with Eq { case Automatic, Rebuild }

    // 適用先の違いは保存先（色・影・群れ）で分ける。フレーム固有の番号やカメラは含めない。
    pub enum ReuseKey with Eq {
        case Bypass
        case Surface(Int32, Bool, ReflectionPolicy)
    }

    pub def reuseKey(mode: ReuseMode, variant: ShaderVariant, coverage: Bool, policy: ReflectionPolicy): ReuseKey =
        match mode {
            case ReuseMode.Rebuild => ReuseKey.Bypass
            case ReuseMode.Automatic => ReuseKey.Surface(Render3d.ProgramKey.kindCodeBitsOf(variant), coverage, policy)
        }

    pub def canReuse(key: ReuseKey, saved: ReuseKey): Bool =
        key != ReuseKey.Bypass and key == saved

    pub def layoutKey(mode: ReuseMode, drawMode: DrawMode, n: Int32, variant: ShaderVariant, coverage: Bool, policy: ReflectionPolicy): ReuseKey =
        if (n < 16 or n > 16384 or drawMode != DrawMode.Instanced) ReuseKey.Bypass
        else reuseKey(mode, variant, coverage, policy)

    // 群れそのものが同じ時だけ head を借りる。材質を再利用するには描画条件も一致させる。
    // handle はフレームの表で引き直すので保存しない。
    pub enum CachedHead {
        case CachedHead(MeshDraw, Option[(ReuseKey, MaterialRequest)])
    }

    pub def lookupHead(heads: IdentityCache.IdentityCache, key: ReuseKey, mm: MultiMesh3d.MultiMesh3d): Option[CachedHead] \ IO =
        if (key == ReuseKey.Bypass) None
        else match IdentityCache.lookup(heads, unchecked_cast(mm as Object)) {
            case Some(entry) => Some(unchecked_cast(entry as CachedHead))
            case None => None
        }

    pub def rememberHead(heads: IdentityCache.IdentityCache, key: ReuseKey, mm: MultiMesh3d.MultiMesh3d, entry: CachedHead): Unit \ IO =
        if (key == ReuseKey.Bypass) ()
        else IdentityCache.put(heads, unchecked_cast(mm as Object), unchecked_cast(entry as Object))

    // layout の heads は描画順。材質の問い合わせは元の配置順なので保存時に一度だけ抽出する。
    // 影は placements が空。色でも材質の無い物は次のコマに問い合わせる必要がない。
    pub def bindingOrder(layout: SpanLayout, placements: Array[Placement, Global]): Array[Int32, Global] \ IO =
        unsafe { Read[Global], Write[Global] } as IO {
            let indices = MutList.empty(Global);
            collectBindings(layout, placements, indices, 0);
            MutList.toArray(Global, indices)
        }

    def collectBindings(layout: SpanLayout, placements: Array[Placement, Global], indices: MutList[Int32, Global], i: Int32): Unit \ IO =
        unsafe { Read[Global], Write[Global] } as IO {
            if (i >= Array.length(placements)) ()
            else {
                if (Array.get(Array.get(i, layout#groupOf), layout#heads) == i and Option.nonEmpty(Array.get(i, placements)#surface))
                    MutList.push(i, indices)
                else ();
                collectBindings(layout, placements, indices, i + 1)
            }
        }
}
