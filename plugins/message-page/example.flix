// 地の文を追加する時に呼ぶ。最初の page は MessagePage.empty()。maxLines は画面に収まる行数。
mod MessagePageExample {
    use Plugin.MessagePage

    pub def narrate(text: String, maxLines: Int32, page: MessagePage.Page): MessagePage.Page =
        let line = MessagePage.plainLine(text, None);
        MessagePage.show(lines -> List.length(lines) <= maxLines, line, page)
}
