// World の conversation を Conversation.empty() で初期化。全文表示キーを押した時だけ呼ぶ。
mod ConversationExample {
    use Plugin.Conversation

    pub def reveal(world: { conversation = Conversation.State[c] | r }): { conversation = Conversation.State[c] | r } =
        if (Conversation.isBlocked(world)) world else Conversation.revealAll(world)
}
