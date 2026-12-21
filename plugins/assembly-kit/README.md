# assembly-kit

ゲームのルートで `bin/fge plugin add assembly-kit --example`。core、3d を使い、[studio3d](../studio3d/README.md) も導入されます。

1. 部品のメッシュ、ワールド変換、材質を Part に渡し、外装に cover を指定します。同じ種類の部品には同じ slot 番号を付けます。
2. 初期状態は Full。rowAt の 0 始まりの行番号を selectSlot に渡すと、その種類だけを表示します。Inside では外装だけを外します。
3. 表示対象が変わったときに prepare の結果を保存し、毎フレーム scene に画面サイズ、空き領域、カメラ角を渡します。空の選択では None を返します。
4. toggleDetails で詳細を切り替えます。gauge に比較元と現在値、範囲、低いほど有利かを指定します。単位と比較範囲はゲーム側で決めます。

[使用例](example.flix) · [テスト](test/)

## 既存の画面に組み込む

- 既存のインスタンス列を使う場合は床や背景を除き、`fromInstances` に渡します。材質と名前を保持します。境界はメッシュとワールド行列から計算するため、スキニング後の変形は追跡しません。
- `layout(size, state)` から slots、preview、stats の矩形を取得します。`slots` の表示と `rowAt` のクリック判定に同じ矩形を渡します。詳細の開閉や決定に割り当てるボタンはゲーム側で選べます。
- `stats` に重要な指標から順に Stat を渡します。通常は先頭 3 行、詳細時は全行と display の文字列が表示されます。画面の高さに合わせて行数を選んでください。
- テクスチャや環境マップを使う場合は scene の結果に元シーンの textures、environmentMap を設定してください。
