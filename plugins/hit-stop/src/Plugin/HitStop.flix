// Evenly spaced impacts in animation frames. Only the visual clock freezes.
// first >= 0, spacing > 0, hold >= 0. Schedule audio on the real clock.
pub mod Plugin.HitStop {
    pub type alias Sequence = {first=Int32, spacing=Int32, hold=Int32}

    pub def impact(seq:Sequence, index:Int32):Int32 =
        seq#first+index*(seq#spacing+seq#hold)

    pub def frame(seq:Sequence, count:Int32, elapsed:Int32):Int32 =
        if(count<=0 or elapsed<=seq#first) elapsed else {
            let offset=elapsed-seq#first;
            let cycle=seq#spacing+seq#hold;
            let complete=offset/cycle;
            let partial=offset-complete*cycle;
            if(complete>=count) elapsed-count*seq#hold
            else elapsed-complete*seq#hold-(if(partial<seq#hold) partial else seq#hold)
        }
}
