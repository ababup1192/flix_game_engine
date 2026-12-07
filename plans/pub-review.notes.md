
- [pub-review-auto 担当] 性能の使い分けの自動化 12 件を plans/pub-review-auto.md に書いた（読むだけ・コード不変）。上位: instances の同形群の自動 instanced・材質の構造 intern・動かない物の自動 static・PostStack の骨組みの構造 intern。
- 画素が変わる恐れ 4 件: 点光源の影の群れ区画割り・ビルボードの並べ替え・2D 静的層の自動区画・自動 static の影の控え。
- 外のゲームは withPostStackParams を 0 本が使う・withPipelinedRendering は全リポで 0 本。誤用の確証は PostStack と Pipelined のみ。

- [pub-review-naming 担当] 名前の分かりにくい物 30 行を plans/pub-review-naming.md に書いた（読むだけ・コード不変）。上位: Render.at（左上）と RawDraw.*At（中心）の At 違い・Render の回転数と他のラジアン・Hash01.at・Color.hex（Option を返すのに fromHex でない）・Timeline の sounds* 6 本。
- 外のゲームを壊す改名は約 25 名（fade・rounded・outlineA など Render の飾りが外 約 520 か所で最大）。外を壊さず先に直せるのは Timeline・Grid・Hit・Query・Curve・Fx など。Persistence・SaveManager は呼び手 0 で pub を外す候補。
- 方針として接尾辞 Of（306 名）At・On・With・For の意味を docs/engine-dev.md の動詞の表へ足すのが手間 S で効く。数は `Mod.名前` の字の当てで下限（use で素の名前にした所は拾えない）。

## pub-review-merge（口をまとめる観点・読むだけ）
- 表は plans/pub-review-merge.md（15 組）。効く順の上位は HeadlessRender 22 本・sinF/Num.sin の同一本体・SoftRaster 10 本・Doc の X/XWith 13 組・Timeline の時刻 3 本立て。
- 外のゲームを壊すのは 15 組中 8 組（#1 #2 #4 #7 #8 #10 #13 #15）。呼び手の数は `Mod.名前` の字の一致で、`use` で素の名前に入れた呼びは数えていない（下限）。
- 注意: scratchpad の cnt.sh は他の担当に上書きされた。自分の数え方は scratchpad/pubmerge/c.sh。内側の数は概数の行がある（#4・#8・#12・#14）。
