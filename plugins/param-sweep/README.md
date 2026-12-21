# param-sweep

ゲームのルートで `bin/fge plugin add param-sweep --example`。core を使います。依存プラグインはありません。

`bin/fge headless ParamSweepExample.report` で 5 × 7 × 4 × 4 の組み合わせを CSV として標準出力に書きます。

- count は各軸の候補数と試行上限を先に検査します。軸が空なら基準条件だけの 1 試行。候補数が 0 以下なら InvalidAxis、上限を超えると TooManyTrials です。
- fold は最後の軸から 0 始まりで進め、試行ごとに集計値を返します。全組み合わせをメモリに保持しません。再現性のため試行ごとに初期状態と乱数シードを設定してください。
- csvRow は全フィールドを引用し、二重引用符をエスケープします。行末の改行は呼び出し側で追加します。

[使用例](example.flix) · [テスト](test/) · [駆動系を含む実行例](../../docs/examples/DriveGrid.flix)
