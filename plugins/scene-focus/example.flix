// 更新の冒頭で入力先とカメラを決定し、入力を処理した後は次のフレームまで選び直さない。
mod SceneFocusExample {
    use Plugin.SceneFocus

    pub enum Mode { case Play case Talk case Menu case Locked }

    pub def modes(menu: Bool, talk: Bool, locked: Bool): (Mode, Mode) =
        let input = SceneFocus.firstActive(Mode.Play, List#{(locked, Mode.Locked), (menu, Mode.Menu), (talk, Mode.Talk)});
        let camera = SceneFocus.firstActive(Mode.Play, List#{(talk, Mode.Talk)});
        (input, camera)
}
