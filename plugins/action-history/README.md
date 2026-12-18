# action-history

確定した操作の直前の状態を保存し、選んだ時点まで戻す。依存プラグインはありません。

```sh
bin/fge plugin add action-history --example
```

## API

`Plugin.ActionHistory.undo(index, history)`

push(limit, snapshot, history) で最新の状態を先頭に追加します。上限が0以下なら空になります。undo は先頭を0として、復元する値とそれより古い履歴を返します。範囲外は None です。入力中の仮状態や音声などの副作用は保存せず、確定時に一度だけ追加します。

[接続例](example.flix) · [テスト](test/)
