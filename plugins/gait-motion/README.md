# gait-motion

試作版。専用の27関節の骨格で動きを確認するためのプラグインです。人物モデルの体格や衣服に合わせた補正は含みません。特に低い姿勢では、手足の滑りや首と襟の重なりをモデルごとに確認してください。

27関節の骨格で歩行・小走り・しゃがみ移動・四つ這い・匍匐前進を生成する。実行時に Python や BVH ファイルは不要。

ゲームのフォルダで `bin/fge plugin add gait-motion --example` を実行する。
初期化時に `Plugin.GaitMotion.makeSkin()` の結果を確認して、Ok の骨格を保存する。
毎フレーム `GaitMotionExample.preview(skin, seconds)` に経過秒を渡すと、自動切り替えの Pose3d が得られる。

歩行だけを再生する場合は次のように書く。呼び出し側の mod で `use fge::{Pose3d, Skin3d}` を宣言する。

```flix
pub def walkAt(skin: Skin3d.Skin3d, seconds: Float64): Pose3d.Pose3d =
    Pose3d.compute(skin, Plugin.GaitMotion.sampleAt(Plugin.GaitMotion.Mode.Walk, seconds))
```

| Mode | 周期（30 fps 換算） |
|---|---|
| Walk | 歩行 32 フレーム |
| Run | 小走り 20 フレーム |
| Mix | 歩行 → 小走り → 歩行 396 フレーム（13.2 秒） |
| CrouchWalk | しゃがみ移動 44 フレーム |
| Crawl | 四つ這い 1.54 秒（46.2 フレーム） |
| ProneCrawl | 匍匐前進 60 フレーム |

## 低い姿勢の移動

上の例の `Mode.Walk` を `Mode.CrouchWalk`、`Mode.Crawl`、`Mode.ProneCrawl` に替える。
Mix は歩行と小走りだけを切り替える。低い姿勢の間の遷移は含まない。

- しゃがみ移動は足裏を水平に保ち、腰を下げて左右の膝を曲げる。
- 四つ這いは対角の手と膝を一緒に前へ出す。左右の膝の位置から骨盤の高さと傾きを決め、肩と手の位置から肘の曲げ方を計算する。
- 匍匐前進は前腕を水平に保ち、反対側の膝を外に開いて引き寄せる。

各周期の前進距離の目安は順に 0.56 m、0.32 m、0.24 m。ゲーム側で +Z 方向に移動させる場合は、周期の進み具合に合わせて距離を加算する。
支持点の目安は手首から下に 4 cm、肘から 5 cm、膝から 7 cm。実際のメッシュに合わせた接触判定は含まない。
3 動作はゲーム用に独自に設定した近似で、元のサンプルの収録動作や臨床計測値ではない。

## 立位から匍匐前進へ

`GaitMotionExample.descend(skin, seconds)` は `Plugin.GaitMotion.descentAt(seconds)` を Pose3d に変換する。
立位から約 1.1 秒で腰を下げ、手をついて左右の膝を順に下ろす。3.4 秒から肘を開き、4.8 秒で
`Mode.ProneCrawl` の先頭につながる。以降は匍匐前進を繰り返す。立ち上がりは 4.8 秒から 0 秒へ逆再生できる。
途中で止める場合は経過秒を固定する。任意の移動中の姿勢からの自動ブレンドは行わない。

## 計測値との比較と荷重の近似

[成人 10 人の四つ這い研究の図 10](https://www.frontiersin.org/journals/neuroscience/articles/10.3389/fnins.2024.1349347/full)
で、自由に選んだ動きの中速条件を参照した。左手の接地時間の平均 1.009 秒と空中時間の平均 0.531 秒を足して周期を決め、
接地率には報告された平均 64.97% を使った。個人ごとの比率の平均と平均時間の比は一致しないため、
この実装の接地は約 1.001 秒、空中は約 0.539 秒になる。膝は従来の 68% を維持する。
移動速度、体格、関節軌跡まで実験に合わせたものではない。

`Plugin.GaitMotion.crawlHandShareAt(seconds)` は四つ這い時の両手合計の鉛直反力を体重で割った推定値を返す。
[Dempster の身体部分係数（表 1）](https://simtk.org/docman/view.php/124/525/NeuromuscularBiomechanicsInertialPropertiesHandout.pdf)
を使い、股関節、肩、頭部の代表点などで前後方向の重心位置を近似する。
手と膝の支持位置はそれぞれ接地している側の平均とする。静的なモーメントのつり合いから
`(重心Z - 膝Z) / (手Z - 膝Z)` を求める。左右の荷重差、加速度、摩擦、足先の反力を無視する。
推定値は姿勢の確認用で、モーションの制御には使っていない。接地点の切り替えで値が跳ぶ場合がある。
臨床検証や筋力推定は行っていない。[OpenSim の逆動力学と静的最適化](https://opensimconfluence.atlassian.net/wiki/spaces/OpenSim/pages/53088203)
で筋力を推定するには、対象に合う筋骨格モデルや運動データ、外力の情報が別途必要になる。

## 座標と制約

時間は秒単位で、フレーム間の姿勢も計算できる。歩行・小走りは左足接地を周期の先頭とする。
座標は m 単位で Y が上、+Z が前、+X が本人の左。
`Skin3d.jointIndex` で hips、head、foot.L、toe.R などの番号を取得し、
`Pose3d.jointTransform` で各パーツを配置できる。

専用の骨格を使う。メッシュは含まない。別の GLB に適用するにはボーンの対応付けと基準姿勢・脚長の調整が必要。
平面上のその場足踏みを想定し、前進、足の水平滑りの補正、地形追従は行わない。

[na-bey/gait-motion](https://github.com/na-bey/gait-motion) 0.1.0 を Flix に移植。
MIT ライセンス全文はコピー先にも残るよう GaitMotion.flix の冒頭に収録。
