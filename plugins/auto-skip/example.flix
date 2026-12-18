// World の autoSkip は AutoSkip.empty() で初期化。入力の押し始めを渡し、メニュー中は自動送りを止める。
mod AutoSkipExample {
    use Plugin.AutoSkip

    pub def controls(menuOpen: Bool, autoPressed: Bool, skipPressed: Bool,
                     world: { autoSkip = AutoSkip.State | r }): { autoSkip = AutoSkip.State | r } =
        if (menuOpen) AutoSkip.stop(world)
        else if (skipPressed) AutoSkip.toggleSkip(world)
        else if (autoPressed) AutoSkip.toggleAuto(world)
        else world
}
