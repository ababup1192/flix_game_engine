# action-graph

技の状態遷移、キャンセル、継続時間をパイプで定義。敵AIにも使える。

## 導入

`bin/fge plugin add action-graph --example`

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

固定更新では Plugin.ActionGraph を use し、ActionGraph.idle(初期状態) を保持。例は ActionGraph.define(Dash, PressX) |> ActionGraph.allowFrom(List#{Free, Kick}) |> ActionGraph.require(ready) |> ActionGraph.duration(10, Free)。各 tick の開始時に enter(active, rules) で先頭の成立した定義を選ぶ。Some((next, event)) なら next を採用し、対応する入力だけ消費する。None なら active を継続。物理更新後に advance(早期終了条件, active) を必ず1回呼ぶ。during(開始, 終了) は遷移元の経過 tick（0 始まり、両端含む）。duration は開始 tick を含み、終了先に入るとその状態で待機する。省略した場合は時間制限なし。Plugin.ActionGraph.step(dt, edges, cursor) で先頭の有効な遷移を選ぶ。戻り値の cursor を保存し、event が Some の時に開始処理を行う。 固定更新では window(first,last,source,target,enabled,event) に受付開始と終了の tick を両端含みで渡す。stepTicks(age,edges,node) は最初に成立した Some((target,event)) を返す。age は遷移時に 0 に戻す。explainTicks(age,edges,node) で候補順に判定理由を確認できる。

## 注意点

enter で先頭の成立した技を選び、そのイベントだけ処理します。物理更新後に advance を1回呼びます。duration は開始 tick を含みます。
