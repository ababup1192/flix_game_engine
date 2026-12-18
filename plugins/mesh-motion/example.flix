// 毎フレーム、現在時刻と目を閉じ切る予定時刻を秒で渡します。
// 戻り値を左右のまばたき用モーフのウェイトに使います。
pub mod MeshMotionExample {
    pub def blinkWeight(now: Float64, closedAt: Float64): Float64 =
        Plugin.Blink.pulse(Plugin.Blink.defaults(), now - closedAt)
}
