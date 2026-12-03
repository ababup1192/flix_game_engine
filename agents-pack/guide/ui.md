### 重なり・UI・字の窓
summary: 重なり順・UI の当たり・字の窓・レターボックス
keywords: ZStack, y ソート, hit, modal, UiFocus, UiTooltip, Flex.wrappedText, レターボックス
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 必ず手前に出す（確認の窓・ポーズ） | `ZStack.topLayer(層, 木)`・層は `SortingLayer` の enum |
| 足元の y で重なり順を決める（y ソート・見下ろしで人が木の裏に回る） | `ZStack.zIndex(Depth.orderAt(足元のy), leaf(人))` |
| 画面ごと動かす・縮める・薄める | `ZStack.mapItems(Render.scaledAllAround(..))` |
| 押す物を見た目の手前から選ぶ（窓の奥を押させない） | 描く木に `ZStack.hit` / `modal` → `SortingLayer.pickFrom` |
| UI のクリックを描いた所で当てる（字の下に並ぶボタン・字だけの項目） | `UiFocus.hitTestUiWith(atlasOf, ..)`・`UiFocusNav.targetsOfUiWith`（atlasOf は描く時と同じ） |
| 説明の窓をはみ出さず置く | `UiTooltip` + `ZStack.topLayer` |
| 会話の窓・通知の帯の高さを、折り返す文章の行数に合わせる（固定の px で書くと 2 行目が下枠に被る） | `Flex.box`（pad つき）の子に `Flex.wrappedText(look, 文)`・文字送りの途中でも窓を変えないなら `Flex.wrappedTextShowing(look, 全文, 見せる分)`。寸法だけなら `TextDraw.wrappedSize(文, atlas, fontSize, wrapWidth)` |
| 窓の比が design と違う時の余り（レターボックス・ピラーボックス。PC の横長の窓に縦の design を出した時の左右など）を、黒でなく背景で塗る | `App.withLetterboxView((ctx, w) -> 絵)`（ぼかした背景を返す・engine の `docs/web-export.md` の「窓の余り」） |
