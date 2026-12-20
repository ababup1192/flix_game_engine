# breakable3d

ロープ、バネ、距離ジョイントごとに過負荷の継続時間を測り、破断したジョイントを物理ワールドから外します。

## 導入

ゲームのルートで `bin/fge plugin add breakable3d --example` を実行します。

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## 接続から破断まで

`use Plugin.Breakable3d` を書き、ジョイントの接続時に監視を登録します。次の例では、7 番は 50 N を超える状態が 0.1 秒続くと破断し、8 番は 100 N を超えた瞬間に破断します。

```flix
let state = Breakable3d.empty()
    |> Breakable3d.watch(7, { limit = 50.0, duration = 0.1 })
    |> Breakable3d.watch(8, { limit = 100.0, duration = 0.0 });
```

物理の固定ステップ直後に、監視対象をまとめて **1 回だけ** 更新します。dt はその固定ステップの秒数です。

```flix
let result = Breakable3d.update(dt, world, state);
```

- `result#world` と `result#state` を両方とも次のステップへ渡します。
- `result#broken` は今回破断したジョイントの id を昇順に並べたリストです。各 id は破断時に一度だけ入ります。効果音や演出に使えます。
- 手動で解除したジョイントは次の更新で監視から外れます。破断イベントは出ません。接続を残して監視だけをやめるには `Breakable3d.unwatch(id, state)` を使います。
- 同じ id を再使用するときは必ず `watch` を呼び直します。経過時間がゼロに戻ります。毎ステップ登録し直すと継続時間を測れません。

## 計測と保存

各固定ステップで、サブステップの絶対軸力の最大値（peak）を使います。圧縮も含み、ピークが上限を超えたらその固定ステップの秒数を加算し、上限以下でゼロに戻します。固定・ヒンジ・スライダーは軸力の計測対象外で、登録しても次の更新で監視から外れます。

監視状態は物理ワールドの保存データに含まれません。ゲーム側で `Breakable3d.watchOf(id, state)` の `Some` に入る settings と elapsed を id ごとに保存し、`Breakable3d.restore(id, saved, state)` で戻します。復元直後など、未計測の間は経過時間を維持します。

## 荷重を自分で渡す場合

`Breakable3d.step(settings, load, dt, elapsed)` は判定だけを返します。張力だけを選ぶ場合などに使います。elapsed は 0.0 から始め、結果の elapsed を次回に渡します。broken が true になったら、ゲーム側で接続を外します。負の設定値や経過時間は 0 として扱います。
