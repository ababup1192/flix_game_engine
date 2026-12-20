# breakable3d

鎖やロープの荷重を受け取り、破断が必要かを判定します。衝撃で即座に切る場合と、過負荷が続いてから切る場合を扱えます。

## 導入

ゲームのルートで `bin/fge plugin add breakable3d --example` を実行します。

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

物理ステップ後に `Breakable3d.step({limit = 50.0, duration = 0.1}, load, dt, elapsed)` を呼びます。load は軸力（N）、dt は固定ステップ幅（秒）です。elapsed はジョイントごとに 0.0 から始め、戻り値の elapsed を次回に渡します。

荷重の絶対値が limit を超えた時間が連続して duration 秒に達すると broken が true になります。duration が 0 なら超えた瞬間に破断します。荷重が制限値以下になると超過時間は 0 に戻ります。負の設定値や時間は 0 として扱います。

## 注意点

broken が true になったら、ゲーム側でジョイントを外して破断済みとして管理します。再接続したら elapsed を 0 に戻します。圧縮荷重を判定から除く場合は、ゲーム側で張力だけを選んでから渡してください。
