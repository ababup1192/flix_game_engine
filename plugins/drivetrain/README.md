# drivetrain

電池、直流モーター、ギヤ、タイヤを 1 本の等価な出力軸にまとめるプラグインです。車体や地形との接触判定はゲーム側で行います。

## 導入

ゲームのルートで `bin/fge plugin add drivetrain --example` を実行します。

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## 固定更新

`use Plugin.Drivetrain` を書き、固定更新で `Drivetrain.step(c, u, dt, s)` を呼びます。次の数値は単位を示すための例です。製品の保証値ではありません。

```flix
let c = {
    motor = { constant = 0.001, resistance = 0.5, rotorInertia = 0.00000004,
        thermalCapacity = 8.0, cooling = 0.1, tempCoefficient = 0.0039 },
    battery = { voltage = 3.0, resistance = 0.1, capacityAh = 1.0 },
    reduction = 24.0/8.0*26.0/22.0,
    wheelInertia = 0.000001, radius = 0.013, substeps = 8
};
let u = { powered = true, normalForce = 1.0, friction = 0.7, speed = 0.0,
    mass = 0.13, externalTorque = 0.0 };
let s = { wheelSpeed = 0.0, charge = 1.0, temperatureRise = 0.0 };
Drivetrain.step(c,u,1.0/240.0,s)
```

- 初期状態 `s` は開始時に 1 回だけ作り、以降は `Some(a)` の `a#state` を引き継ぎます。出力軸の角速度は rad/s。モーターの角速度は `c#reduction * a#state#wheelSpeed`。charge は 0〜1、temperatureRise は周囲からの温度差 K です。
- `a#impulse` は全サブステップの合計力積 N·s。前方を正とし、車速に `a#impulse/u#mass` を加えるか、接地点に同じ力積を 1 回だけ与えます。剛体ソルバーで同じ前後方向の摩擦を重複して加えないでください。
- `a#peakTorque` はこの更新内の出力軸伝達トルクの絶対値の最大 N·m。破断しきい値との比較に使えます。単位は力 N と異なり、距離ジョイントの反力と直接比較できません。破断したときの接続変更はゲーム側で行います。
- `a#current` は最後のサブステップの電流 A、`a#terminalVoltage` はそのときの電池端子電圧 V。無負荷でも外部から回せます。電源オフ・残量ゼロ・逆起電力が電池電圧を超える場合は電流ゼロです。
- `dt` は秒。正の値を指定します。入力が単位範囲外、非有限または出力が非有限なら `None` です。ゲーム側で設定を確認してください。

## パラメータ

|欄|単位と条件|
|---|---|
|motor.constant|トルク定数 N·m/A と逆起電力定数 V·s/rad を SI で同じ値とする。正値|
|motor.resistance / rotorInertia|周囲温度での巻線抵抗 Ω、ローター慣性 kg·m²。ともに正値|
|motor.thermalCapacity / cooling / tempCoefficient|熱容量 J/K は正値、放熱係数 W/K と抵抗温度係数 1/K は 0 以上|
|battery.voltage / resistance / capacityAh|開放電圧 V と内部抵抗 Ω は 0 以上。定格容量 Ah は正値|
|reduction / wheelInertia / radius|モーター回転数 ÷ 出力軸回転数、出力側の合計慣性 kg·m²、転がり半径 m。いずれも正値|
|substeps|固定ステップを等分する数。1〜1024|
|normalForce / friction|合計接地荷重 N と摩擦係数。0 以上。ジャンプ中は荷重 0 で空転|
|speed / mass|路面に対する前後方向の接地点速度 m/s、車体の前後方向の有効質量 kg。質量は正値|
|externalTorque|タイヤの摩擦を除いた出力軸への外力トルク N·m。前進を正とし、前進への抵抗は負|

ギヤの反射慣性は出力軸側でローター慣性の減速比の 2 乗倍です。接地力積を摩擦係数 × 荷重 × 時間で制限し、タイヤの反トルクを電流に反映します。逆起電力と接地を各サブステップの終端で解き、巻線の発熱と放熱を温度に反映します。

理想的な固定ギヤ比、全輪同速、一定の電池開放電圧を仮定します。歯の形状・ガタ・破損、左右輪の差動、巻線インダクタンス、回生充電、電流制限回路、静止摩擦と動摩擦の違いは扱いません。逆転を防ぐブレーキが必要な場合は外力トルクの符号と上限を車体側で設定してください。

## 歯欠けの判定

`wheelAngleDelta` は 1 更新の出力軸の回転量、`peakAngleDelta` は最大トルクが発生したサブステップの終了時までの回転量です。正負のあるラジアンで返します。

`Drivetrain.overloadedTooth(teeth, startAngle, limit, a)` は出力ギヤの歯数、更新前の角度、許容トルク N·m、step の結果を受け取ります。最大トルクが上限を超えたとき、その位置の歯番号を 0 始まりで返します。逆回転にも対応します。次の更新では startAngle に wheelAngleDelta を加えます。

1 更新につき最大 1 件の判定です。歯ごとの応力や疲労の解析は行いません。欠けた歯の保持と表示、破損後の動力伝達はゲーム側で決めます。角度の精度を上げる場合は 1 サブステップの回転量が歯の間隔より小さくなるよう設定してください。

[ギヤ比などを変えて加速を比較するサンプル](../../docs/examples/DriveGrid.flix)
