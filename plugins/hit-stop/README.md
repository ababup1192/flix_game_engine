# hit-stop

連続攻撃の衝撃に合わせて演出を一時停止します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add hit-stop --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.HitStop.frame({first=12, spacing=20, hold=3}, 4, elapsed)` で、最初の停止を12フレーム目、停止時間を各3フレームに設定します。

## 注意点

間隔は正の値にします。音の再生には元の経過時間を使い、停止後のフレームを次の入力に戻さないようにします。
