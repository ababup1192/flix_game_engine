// 初回の会話開始時に Yarn のプログラムと開始ノードを渡す。以後は返った Stage を保存し、tick と advance に渡す。
// ここでは拡張状態に Unit を使い、1 行の台詞が画面の 1 行に収まる想定でページを区切る。
mod NovelStageExample {
    use Plugin.NovelStage
    use fge::{Clock, Yarn}

    pub def start(program: Yarn.Program, node: String, now: Clock.Time[c], maxLines: Int32): NovelStage.Stage[c] =
        let cfg = NovelStage.defaultConfig();
        let drv = NovelStage.driver(program, cfg, lines -> List.length(lines) <= maxLines);
        let (stage, _) = NovelStage.open(drv, node, now, NovelStage.empty(cfg), ());
        stage
}
