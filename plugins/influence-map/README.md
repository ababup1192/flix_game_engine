# influence-map

敵の攻撃範囲や味方の支援範囲を重ねて位置を評価します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add influence-map --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.InfluenceMap.sample(sources, influence, pos)` は各要素の影響を合計します。複数地点の評価には `Plugin.InfluenceMap.build`、複数のマップの重み付き合計には `Plugin.InfluenceMap.combine` を使います。

## 注意点

合計値に上限はありません。combine ではマップにない位置の値を 0 として扱います。
