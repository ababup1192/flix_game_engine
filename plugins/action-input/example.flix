mod ActionInputExample {
    use Plugin.ActionInput

    pub def dash(): Option[(Int32, Int32)] =
        ActionInput.empty()
            |> ActionInput.push("dash", (1, -1), 3)
            |> ActionInput.peek("dash")
}
