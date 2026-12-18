// 攻撃開始からの実フレームを渡す。戻り値の frame で描画し、playSound が true のフレームで一度だけ音を出す。
// 最初の打撃は 6 フレーム目。2 打目までの動きは 8 フレーム、各停止は 2 フレーム。
mod HitStopExample {
    use Plugin.HitStop

    pub def doubleStrike(elapsed: Int32): { frame = Int32, playSound = Bool } =
        let seq = { first = 6, spacing = 8, hold = 2 };
        { frame = HitStop.frame(seq, 2, elapsed),
          playSound = elapsed == HitStop.impact(seq, 0) or elapsed == HitStop.impact(seq, 1) }
}
