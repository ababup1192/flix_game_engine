# scene-focus

入力先とカメラを優先順に選び、ゲームの時計を制御する。依存プラグインはありません。

```sh
bin/fge plugin add scene-focus --example
```

## API

`Plugin.SceneFocus.firstActive(defaultMode, candidates)`

firstActive は先頭から有効な候補を一つだけ返します。同じ優先度でも順序は固定してください。入力を遮断する演出には操作を受け取らないモードを指定します。カメラの候補にメニューを含めなければ、背後の構図を保てます。候補には軽い ID を渡し、選択後にだけ実際の処理やカメラの構築を行います。

pace は停止状態から Clock.Pace を返します。App.addClock の paceOf に使い、時計の更新は App に任せます。ポーズの間も UI の時計には pace(false) を指定します。

[接続例](example.flix) · [テスト](test/)
