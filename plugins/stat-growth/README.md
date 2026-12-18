# stat-growth

ステータスごとに独立した成長判定を行う。依存プラグインはありません。

```sh
bin/fge plugin add stat-growth --example
```

## API

`Plugin.StatGrowth.roll(rates, draw)`

rates は百分率の Vector、draw は項目番号から 0〜99 を返す関数です。roll は成長した項目番号を昇順で返します。成長幅や上限はゲームで決めます。mask は先頭31項目までを Int32 のビットに保存します。項目数が多いときは roll を使います。

[接続例](example.flix) · [テスト](test/)
