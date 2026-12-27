# presentation-kit

カメラの寄りと戻り、数の数え上げ、確認待ちを制御する。接続例で使う hit-stop も一緒に導入します。

```sh
bin/fge plugin add presentation-kit --example
```

## API

`Plugin.PresentationKit.zoom(ease, timing)`

zoom は進入時の進捗 progress と到着フラグ arrived を使い、寄りの強さと戻りの進捗を返します。elapsed は演出の基準時刻からの秒数で、hold から finish まで戻ります。locked にすると finish まで寄りを保ちます。ease で 0〜1 にクランプしてください。

countUpValues は行（`{ start, goal }`）の値を上の行から順に perRow ずつかけて増やします。elapsed と perRow は同じ単位なら秒でもコマでもかまいません。countUpRowAt は今の行（区切りちょうどは終わった方）、countUpEnd は全部終わる時刻、countUpSkip は次の区切り（早送り）です。行の間で止める時は、ゲーム側で elapsed を今の行の終わりに抑えます。

以前の gauge は無くなりました。写し直す時は次のように置き換えます（コマで数える例）。

```flix
// 前: PresentationKit.gauge(a#xp, gain, 100, up, t, 40)
// 後:
let goal = if (up) 100 else a#xp;
let row = { start = Int32.toInt64(a#xp + (if (up) 100 else 0) - gain), goal = Int32.toInt64(goal) };
List.head(PresentationKit.countUpValues(row :: Nil, 40.0, Int32.toFloat64(t)))
    |> Option.flatMap(Int64.tryToInt32) |> Option.getWithDefault(goal)                // Int32
```

waitForConfirm は remaining が rest 以下になると確認入力まで停止します。演出の停止中も入力と音声には実時間を使います。

[例](example.flix)は結果の画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> PresentationKitExample.app())` で開けます。 · [テスト](test/)
