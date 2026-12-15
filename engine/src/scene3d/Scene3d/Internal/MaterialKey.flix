// Scene3d.Internal.MaterialKey — 材質の値から作る字の鍵（Material3d は Eq を持たない閉じた型なので、同じ材質かを字で比べる）。

/// 材質の鍵の中身。ゲームは呼ばない。
pub mod Scene3d.Internal.MaterialKey {

    /// 形のつなぎ（staticGroup）が見る材質の鍵（描き手の batch の鍵と、絵の名前と、emissionIntensity）。
    /// 木の欄は 64 bit のハッシュ（shaderHash）で、違う木が同じ鍵になりうる。同じ鍵の物を 1 つにまとめる所は木を比べて確かめる
    /// （Scene3d.StaticBatch.planFromKeys・Decal3d.Internal.Merge.withCheckedKeys）。
    pub def materialKeyOf(m: Scene3d.MaterialFields): String =
        let wrap = if (m#wrap == Scene3d.Wrap.Clamp) "clamp" else "repeat";
        let reads = Scene3d.Backend.materialTexReadsOf(m) |> List.map(match (name, filter) -> "${name}:${filter}") |> String.intercalate(",");
        let params = Map.toList(m#params) |> List.map(match (k, v) -> "${k}=${v}") |> String.intercalate(",");
        let cutout = if (m#cutout and m#cutoutThreshold != Scene3d.Backend.defaultCutoutThreshold()) "true@${m#cutoutThreshold}" else "${m#cutout}";
        // WhyNot: 環境マップの材質に reflections の欄を書かない — 欄を足す前の鍵の字を保つ。
        // WhyNot: PBR の無い材質の ScreenSpace に鍵を足さない — 映り込みが出ない材質を別の物として扱わない。
        let reflections = if (m#reflections == Scene3d.Reflections.ScreenSpace and Option.nonEmpty(m#metallicRoughnessShade)) "|ssr" else "";
        // WhyNot: 偽の時に tf の欄を書かない — 欄を足す前の鍵の字を保つ。
        let transmission = (if (m#thinSheet) "|ts" else "") + (if (m#transmissionFresnel) "|tf" else "");
        // WhyNot: clearcoat の無い材質に cc の欄を書かない — 欄を足す前の鍵の字を保つ。
        let clearcoat = match m#clearcoat {
            case Some(c) if c#strength > 0.0 and Option.nonEmpty(m#metallicRoughnessShade) => "|cc=${c#strength},${c#roughness}"
            case _ => ""
        };
        "${force m#shaderHash}|${wrap}|${cutout}|${m#doubleSided}|${m#emissionIntensity}|${m#maxMipLevels}|${reads}|${params}${reflections}${transmission}${clearcoat}"

    /// materialKeyOf に、つながない材質（半透明・法線マップ・法線マップの流れ・metallicRoughness・screenAoOnBlend・風）の欄も足した鍵。
    /// 欄の違う材質の物を 1 つの形につないで、頭の材質で描いてしまわない所（デカールのつなぎ）が使う。
    // WhyNot: materialKeyOf そのものに欄を足さない — staticGroup は半透明と法線マップの物をつながないので、足すと既存の鍵の字だけが変わる。
    pub def fullMaterialKeyOf(m: Scene3d.MaterialFields): String =
        let normal = m#normalMap |> Option.map(n -> "${n#texture}*${n#strength}" + (if (m#heightDepth == 0.0) "" else ":height=${m#heightDepth}")) |> Option.getWithDefault("-");
        let pbr = m#metallicRoughness |> Option.map(r -> "${r#metallic},${r#roughness},${r#texture}") |> Option.getWithDefault("-");
        // WhyNot: 風の無い材質に wind の欄を書かない — 欄を足す前の鍵の字を保つ。
        let wind = if (Scene3d.Internal.Wind.isOffset(m)) "|wind=${Scene3d.Internal.Wind.uniformOf(m)}" else "";
        // WhyNot: 法線マップが流れない材質に flow の欄を書かない — 欄を足す前の鍵の字を保つ。
        let flow = if (Option.isEmpty(m#normalFlows)) "" else "|flow=${Scene3d.Internal.NormalLayers.keyOf(m)}";
        // WhyNot: デカールでない材質に decal の欄を書かない — 欄を足す前の鍵の字を保つ。
        let decal = if (m#decal) "|decal" else "";
        "${materialKeyOf(m)}|blend=${m#blend}|normal=${normal}|pbr=${pbr}|ab=${m#screenAoOnBlend}${wind}${flow}${decal}"
}
