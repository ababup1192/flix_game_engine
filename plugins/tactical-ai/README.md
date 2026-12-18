# tactical-ai

行動順と味方の移動予約を考慮して攻撃対象や移動先を絞ります。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add tactical-ai --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.TacticalAi.urgency(matches, upcoming)` で次の手番が近い対象を優先できます。`Plugin.TacticalAi.available(keyOf, reserved, candidates)` は予約と競合する候補を取り除きます。予約済みのキーを Set に保存し、keyOf で各候補からそのキーを取得します。

## 注意点

手番を近い順に並べます。先頭で一致すると 1.0、以降は一手ごとに半減し、一度も一致しない場合は 0.0 です。
