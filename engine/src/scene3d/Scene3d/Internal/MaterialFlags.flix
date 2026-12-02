// Scene3d.Internal.MaterialFlags — ゲームの API に出さない材質の旗を立てる。

/// 材質の内側の旗。ゲームは呼ばない。
pub mod Scene3d.Internal.MaterialFlags {

    /// 半透明でも画面の上の SSAO を受ける材質（デカールの板。下の不透明な面と同じ暗さになる）。
    // WhyNot: ゲームの with… にしない — 奥行きの絵に入らない半透明の物が受けると、その奥の面の暗さを拾って嘘の影になる。
    //   真下に面が貼りついている板だけが、その暗さを自分の物として受けてよい。
    pub def withScreenAoOnBlend(m: Scene3d.Material3d): Scene3d.Material3d =
        let Scene3d.MaterialData.MaterialData(r) = m;
        Scene3d.MaterialData.MaterialData({ screenAoOnBlend = true | r })

    /// emission に（1 − Fresnel）を掛ける材質（水。映り込みが強い浅い角度で、透けた底が強く出すぎないようにする）。
    // WhyNot: ゲームの with… にしない — 光の式の Fresnel と同じ F0 の式を読むので、PBR と ScreenSpace の映り込みを持つ透けた材質（水）の組み方に結び付いている。
    pub def withTransmissionFresnel(m: Scene3d.Material3d): Scene3d.Material3d =
        let Scene3d.MaterialData.MaterialData(r) = m;
        Scene3d.MaterialData.MaterialData({ transmissionFresnel = true | r })

    /// デカールの板の材質（不透明の写しがある場面で、写しの前に描いて写しに入れる）。
    // WhyNot: screenAoOnBlend を印に流用しない — あれは SSAO の受け方の旗で、デカールの置き場の決めとは別の理由で変わる。
    pub def withDecal(m: Scene3d.Material3d): Scene3d.Material3d =
        let Scene3d.MaterialData.MaterialData(r) = m;
        Scene3d.MaterialData.MaterialData({ decal = true | r })
}
