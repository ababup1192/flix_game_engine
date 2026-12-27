# Kit を組み合わせる

## 誰が何を決めるか

ゲームが World、乱数列、入力、時刻、描画を管理します。Kit の公開関数は必要な値を受け取り、次の値や表示用データを返します。ゲームの World 型、キー割り当て、カメラ座標、職業名を前提にしません。Kit 同士の依存は plugin.json の requires に宣言します。接続例だけで必要な場合も、単独で導入できるように宣言します。

| ゲームが決めること | 使える機能 |
|---|---|
| 部屋の種類、形状、乱数、通路、配置禁止マス | [Roguelike Kit](roguelike-kit/README.md) で重複なしの抽選、マス判定、部屋の中心をつなぐ通路の生成 |
| 視界の計算、地形と敵の表示 | [2D RPG Kit](rpg2d-kit/README.md) で現在の視界と探索済みのマスを管理 |
| 手番コスト、戦闘式、武器と射程 | [Tactical RPG Kit](tactical-rpg-kit/README.md) で行動順、命中、反撃の予測 |
| 会話を開く条件と描画 | [Novel Stage](novel-stage/README.md) で Yarn の進行と表示用データ |
| 寄りの強さ、停止時間、演出の終了条件 | [Presentation Kit](presentation-kit/README.md) でズーム、数の数え上げ、確認待ち |

## 1フレームの順序

1. 入力前の状態から [Scene Focus](scene-focus/README.md) で入力先を一つ選びます。操作禁止の間は明示的にロックを選びます。カメラは独立して選び、メニューで背後の会話を隠さずに済むようにします。優先順はゲームごとに固定します。
2. [Clock](../docs/clock.md) を用途ごとに1回進めます。ゲームを止めてもメニューと会話は実時間で動かせます。App.addClock が進めた時計はそのまま読みます。
3. 選ばれた入力先だけが決定キーを受け取ります。会話を閉じても、同じ入力を戦闘へ渡しません。移動プレビューではターンも乱数も消費しません。
4. 手番の確定時に [Action History](action-history/README.md) へ操作前の状態を記録します。巻き戻し後は未確定の反撃や演出をゲームが破棄します。履歴に音声再生や通信処理を含めません。
5. 描画時に選んだカメラだけを構築します。戦闘予測の preview は手番順に独立した攻撃を評価します。途中の死亡や状態変化を反映した連戦予測には、ゲームの戦闘処理を状態のコピーに適用します。

## 検証

[併用テスト](../testdata/plugin-composition/TestKitComposition.flix) では会話中のメニューと時計、生成された部屋での操作ロックと戦闘、パズルの巻き戻し、スコア演出の一時停止を検査します。新しい Kit を追加するときは、単独導入に加えて、別の Kit と同時に有効になる場面を1つ追加します。

```sh
bin/fge plugin check
bash testdata/plugin-composition/check.sh templates/game-starter-3d --combined
```

2行目には依存ファイルを解決済みのゲームを指定します。個別にコンパイルする場合は --combined を外します。
