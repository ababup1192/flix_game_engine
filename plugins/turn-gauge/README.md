# turn-gauge

各ユニットのゲージから次の行動者と行動順を求めます。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add turn-gauge --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

[例](example.flix)は行動順の画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> TurnGaugeExample.app())` で開けます。

## API

`Plugin.TurnGauge.preview(rules, 8, units)` で8手先まで予測します。次の行動者だけが必要なら `Plugin.TurnGauge.next` を使います。

## 注意点

IDは重複させず、コストとゲージの増加量は正の値にします。同時に行動可能になる場合はIDの小さい順です。行動不能なユニットは事前に除外します。
