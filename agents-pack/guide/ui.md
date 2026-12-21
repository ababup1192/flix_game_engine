### 重なり・UI・字の窓
summary: 重なり順・UI の当たり・字の窓・レターボックス
keywords: ZStack, y ソート, hit, modal, UiFocus, UiTooltip, Flex.wrappedText, レターボックス
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 必ず手前に出す（確認の窓・ポーズ） | `ZStack.topLayer(層, 木)`・層は `SortingLayer` の enum |
| 2D の重なり順を足元の y 座標で決める（見下ろしの y ソート） | `ZStack.zIndex(Depth.orderAt(足元のy), leaf(人))` |
| 画面ごと動かす・縮める・薄める | `ZStack.mapItems(Render.scaledAllAround(..))` |
| 押す物を手前から選ぶ | 描く木に `ZStack.hit` / `modal` → `SortingLayer.pickFrom` |
| UI のクリックを描いた所で当てる | `UiFocus.hitTestUiWith(atlasOf, ..)`・`UiFocusNav.targetsOfUiWith`（atlasOf は描く時と同じ） |
| 説明の窓をはみ出さず置く | `UiTooltip` + `ZStack.topLayer` |
| 会話の窓・通知の高さを文章の行数に合わせる | `Flex.box` の子に `Flex.wrappedText(look, 文)`（固定の px で書かない） |
| 文字送りの途中でも窓の高さを変えない・寸法だけ欲しい | `Flex.wrappedTextShowing(look, 全文, 見せる分)`・`TextDraw.wrappedSize(文, atlas, fontSize, wrapWidth)` |
| レターボックスを黒でなく背景で塗る | `App.withLetterboxView((ctx, w) -> 絵)` |
