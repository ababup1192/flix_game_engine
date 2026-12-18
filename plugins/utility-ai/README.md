# utility-ai

効果や安全度など複数の基準を組み合わせて行動を選びます。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add utility-ai --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.UtilityAi.factor(label, weight, evaluate)` で評価基準を作り、`Plugin.UtilityAi.chooseFrom(mode, roll, factors, candidates)` で選択します。`Plugin.UtilityAi.explain` で候補ごとの点数の内訳を調べられます。

## 注意点

評価関数の値は 0〜1 に制限されてから重みが掛かります。Best で同点の場合は先頭が選ばれます。候補が空なら None です。
