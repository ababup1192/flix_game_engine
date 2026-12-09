# UiButton 引き継ぎメモ（worktree ui-button・未 commit）
設計:
- `UiButton`（engine_world/src/UiButton.flix・src/engine_world に symlink）。pub: Style・Press・Button・panel・isHovered・make。
- make(ctx: App.ViewCtx, press: Press, rect, label, style): Button = { items, clicked }。press は { cursor, clicked } を frame#cursor・frame#mouseClicked から作る（pressOf は足さない）。
- 字は TextDraw.centeredAt を再利用。当たりは Rect2.hasPoint。枠は外の box + 内の box（地）。z: 枠 z・地 z+1・字 z+2。hover は hoverFill で地を替える。
- 宣言 UI（UiDoc）は layoutRects / UiFocus.hitTestUi が別物で、.ui.json が要る。UiButton は View の中で矩形 1 枚の即時描画。重複なし・レイアウト機構なし。
- 名前: make（渡した部品から作る）・panel（部品名）・isHovered（is*）。
テスト: engine_world/test/TestUiButton.flix 7 本（中=true・外=false・hoverのみ=false・字1・枠と地2・枠幅0で地のみ・panel に字なし）。
docs: docs/modules/ui.md に 2 行・api-digest 作り直し済み。guide の同義語表は触っていない（button の組は guide-synonyms 側）。
