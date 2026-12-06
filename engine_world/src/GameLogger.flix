// GameLogger — 戦闘などで起きたことを 1 行ずつログに積み、あとでまとめて取り出す effect。
// メッセージをその場で表示せず貯めておけるので、表示は好きなタイミング（毎フレーム末尾など）で
// 一括して組み立て直せる。
// 利用例: 「〇〇が攻撃」を積む / ターン区切りを入れる / 溜まった行を取り出してログ欄を作り直す。
// 注意: 蓄積先の Ref は `withLogger` の closure に隠れ、外からは見えない。
pub mod GameLogger {

    pub eff GameLogger {
        /// プレイヤー側のメッセージを白色で 1 行積む
        def playerLog(msg: String): Unit
        /// 敵側のメッセージを赤色で 1 行積む
        def enemyLog(msg: String): Unit
        /// ゲームオーバーを濃赤で 1 行積む（プレイヤー HP=0 時の通知）。
        /// 通常の `enemyLog` より目立たせるため別色で扱う。
        def gameOverLog(msg: String): Unit
        /// 1 ターン終わり（味方ターン + 敵ターン = 1 ターン）。
        /// 内部のターン番号を +1 する。次の playerLog/enemyLog から prefix が更新される。
        def endTurn(): Unit
        /// engine 内部用: 蓄積された Entry を古→新の順で返し、内部キューを空にする
        def drainEntries(): List[Entry]
    }

    /// 1 行のログエントリ。色は color で Text に乗算する。
    pub type alias Entry = { text = String, color = Color }

}
