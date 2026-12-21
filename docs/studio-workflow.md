# 3D モデルの鑑賞、撮影と駆動系の検証

## 組み立て画面

ゲームのルートで必要なプラグインだけ追加します。assembly-kit は studio3d も一緒に導入します。

```sh
bin/fge plugin add assembly-kit --example
bin/fge plugin add drivetrain --example
bin/fge plugin add param-sweep --example
```

- [studio3d](../plugins/studio3d/README.md) は材質、照明、鑑賞カメラを提供します。色と光沢は調整用の初期値です。
- [assembly-kit](../plugins/assembly-kit/README.md) は完成状態、部品単体、外装を外した状態を切り替えます。比較ゲージの基準値、良し悪しの方向、単位はゲーム側で指定します。
- [drivetrain](../plugins/drivetrain/README.md) は 1 本の等価軸にモーターとタイヤの回転を換算します。接地力積を車体に 1 回だけ適用し、空中では接地荷重を 0 にします。
- [param-sweep](../plugins/param-sweep/README.md) は候補の組み合わせを列挙して集計します。

### 既存の 3D モデルを表示枠に合わせる

床を除いた `instances` に対し、部品の構成や姿勢が変わったときに `AssemblyKit.fromInstances(instances)` を呼びます。結果が Some のときに中身を preview に渡します。次の例は既存のテクスチャと反射用マップを残し、画面左側にリストを置く場合です。

```flix
let area = AssemblyKit.layout(size, state)#preview;
let orbit = { yaw = angle, pitch = 0.52, fovY = 0.56 };
AssemblyKit.scene(preview, size, area, orbit)
    |> Option.map(s -> { textures = original#textures, environmentMap = original#environmentMap | s })
```

## PNG と MP4

撮影のオプションには対応する CLI と engine_full が両方必要です。古いゲームにプラグインだけ追加しても撮影の実装は変わりません。標準の SceneRender と FlowVideo を使い、設計サイズが 480 × 300 の場合は次のように指定します。

```sh
bin/fge render main --resolution 1920x1200
bin/fge video e2e/showcase.flow --resolution 1920x1200 --fps 30 --quality high --duration 60
```

- 解像度は project.json の designWidth と designHeight を同じ正の整数で拡大します。各辺は 8192 px までで、MP4 は両辺とも偶数が必要です。省略時は従来のゲーム設定を使います。
- H.264 の CRF は draft が 28、standard が 20、high が 16。既定は standard です。
- duration は出力の上限秒数です。倍速と間引きの後で 1 フレーム未満の端数を切り捨てます。短い動画を延長しません。flow の検証は最後まで行うため、範囲外のエラーも検出します。
- 見せたい区間は flow の `mark in_名前` と `mark out_名前` で指定します。duration を指定するときは flow の fps が出力 fps の整数倍になるようにしてください。

## 直線加速を 560 通り試す

[DriveGrid.flix](examples/DriveGrid.flix) を drivetrain と param-sweep を入れたゲームの src/dev にコピーし、ゲームのルートで実行します。

```sh
bin/fge headless DriveGrid.report > drive-grid.csv
```

ギヤ比 5 種、モーター定数 7 種、電池内部抵抗 4 種、車重 4 種を総当たりします。各試行は静止、電池残量 100%、周囲温度から開始します。1 秒を 120 回に分け、各更新をさらに 4 分割します。出力は入力 4 列に加えて 1 秒後の速度 m/s と巻線の温度上昇 K です。サンプルの係数は仮定値です。コース走行の検証にはゲーム側の路面、接触、完走判定が必要です。
