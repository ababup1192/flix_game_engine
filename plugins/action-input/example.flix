// ActionInputExample.dash() は方向を保存して読み出す例。成立時だけ consume し、各 tick の末尾で advance します。
mod ActionInputExample {
    use Plugin.ActionInput

    pub def dash(): Option[(Int32, Int32)] =
        ActionInput.empty()
            |> ActionInput.push("dash", (1, -1), 3)
            |> ActionInput.peek("dash")
}
