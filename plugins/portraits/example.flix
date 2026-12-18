// 台詞が切り替わった時に呼ぶ。画面にいない話者は地の文と同じ扱いにする。描画には Portraits.view を使う。
mod PortraitsExample {
    use Plugin.Portraits
    use fge::{Clock}

    pub def highlight(now: Clock.Time[c], cfg: Portraits.Config, name: String, state: Portraits.State[c]): Portraits.State[c] =
        let speaker = if (Portraits.isShown(name, state)) Some(name) else None;
        Portraits.withSpeaker(now, cfg, speaker, state)
}
