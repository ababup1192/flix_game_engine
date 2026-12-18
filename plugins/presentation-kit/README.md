# presentation-kit

カメラの寄りと戻り、ゲージの補間、確認待ちを制御する。接続例で使う hit-stop も一緒に導入します。

```sh
bin/fge plugin add presentation-kit --example
```

## API

`Plugin.PresentationKit.zoom(ease, timing)`

zoom は進入時の進捗 progress と到着フラグ arrived を使い、寄りの強さと戻りの進捗を返します。elapsed は演出の基準時刻からの秒数で、hold から finish まで戻ります。locked にすると finish まで寄りを保ちます。ease で 0〜1 にクランプしてください。

gauge は整数ゲージを指定フレーム数で補間します。越境したら threshold で止めます。一度に越える区切りは1つです。waitForConfirm は remaining が rest 以下になると確認入力まで停止します。演出の停止中も入力と音声には実時間を使います。

[接続例](example.flix) · [テスト](test/)
