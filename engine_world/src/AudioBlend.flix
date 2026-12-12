// AudioBlend — 連続パラメータ（RPM・風速など）に応じて複数ループ音声を等電力（cos/sin）で滑らかにブレンドする（Blend Container 相当）。
// 登録された全レイヤーを常に App.Sustain へ出し、範囲外の層は volume = 0.0 で維持する（App.withSustained は volume = 0.0 でも再生位置を保持するため無改造で途切れない）。
// 注意: 音量 0 の層も AudioMixer.markSustainedBusy で稼働扱いになるため、BGM ダッキングのトリガーになるバスとは別バスで使用すること。
pub mod AudioBlend {

    pub type alias Layer = {
        name = String,
        center = Float64,
        minPitch = Float64,
        maxPitch = Float64
    }

    /// App.Sustain と同一構造のレコード（audio 役から app 役への逆依存を避けつつ、そのまま App.withSustained へ渡せる）。
    pub type alias Sustain = { name = String, volume = Float64, pitch = Float64 }

    /// 連続値 param（例: エンジン RPM）と基準ゲイン masterGain から、全レイヤー分の Sustain を返す。
    /// layers が空なら Nil、center が非昇順でも内部で安定ソートし、center 重複時はゼロ除算を避けて安全に処理する。
    pub def blend(param: Float64, masterGain: Float64, layers: List[Layer]): List[Sustain] =
        let sorted = Sort.sortStableBy(l -> l#center, layers);
        let gain = Float64.max(0.0, masterGain);
        let pitchOf = (l: Layer) -> {
            let raw = if (l#center > 1.0e-6) param / l#center else 1.0;
            Float64.max(l#minPitch, Float64.min(l#maxPitch, raw))
        };
        match sorted {
            case Nil => Nil
            case single :: Nil =>
                { name = single#name, volume = gain, pitch = pitchOf(single) } :: Nil
            case _ =>
                let vec = List.toVector(sorted);
                let n = Vector.length(vec);
                let first = Vector.get(0, vec);
                let last = Vector.get(n - 1, vec);
                let (loIdx, hiIdx, loWeight, hiWeight) =
                    if (param <= first#center) (0, 0, 1.0, 0.0)
                    else if (param >= last#center) (n - 1, n - 1, 1.0, 0.0)
                    else {
                        let idx = findSegment(vec, param, 0, n - 1);
                        let a = Vector.get(idx, vec);
                        let b = Vector.get(idx + 1, vec);
                        let span = b#center - a#center;
                        if (span <= 1.0e-9) (idx, idx + 1, 0.7071067811865476, 0.7071067811865476)
                        else {
                            let t = Float64.max(0.0, Float64.min(1.0, (param - a#center) / span));
                            let angle = t * (Num.pi() * 0.5);
                            (idx, idx + 1, Num.cos(angle), Num.sin(angle))
                        }
                    };
                List.range(0, n) |> List.map(i -> {
                    let l = Vector.get(i, vec);
                    let w =
                        if (i == loIdx and i == hiIdx) loWeight
                        else if (i == loIdx) loWeight
                        else if (i == hiIdx) hiWeight
                        else 0.0;
                    { name = l#name, volume = gain * w, pitch = pitchOf(l) }
                })
        }

    def findSegment(vec: Vector[Layer], param: Float64, i: Int32, lastIdx: Int32): Int32 =
        if (i >= lastIdx - 1) lastIdx - 1
        else if (param <= Vector.get(i + 1, vec)#center) i
        else findSegment(vec, param, i + 1, lastIdx)
}
