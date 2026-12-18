// 行動を選ぶ時に、実行可能な候補と、効果と安全度をそれぞれ 0〜1 で返す関数を渡します。
// 候補がないときは None を受け取り、ゲーム側で待機などを選びます。
pub mod UtilityAiExample {
    pub def bestAction(actions: List[a], benefit: a -> Float64, safety: a -> Float64): Option[a] =
        let gain = Plugin.UtilityAi.factor("効果", 2.0, benefit);
        let safe = Plugin.UtilityAi.factor("安全度", 1.0, safety);
        Plugin.UtilityAi.chooseFrom(Plugin.UtilityAi.Mode.Best, 0.0, gain :: safe :: Nil, actions)
}
