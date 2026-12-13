# 灯籠ベンチのUnity版

- 実装は scratch/tomori/UnityBench。FGE・Godotと同じメッシュと灯籠データを使用。カメラはUnityの+Z前方に変換する。Metal、組み込みレンダリング、両面・頂点カラー×個別色、VSync・影・AA・HDRを無効、500個ずつ Graphics.RenderMeshInstanced に渡す。
- 実行は ./build.sh の後 MODE=1 WARM=90 N=300 ./run.sh。0は固定、1は全個体移動。CHECK=1 は検証用の最終フレームを保存するため計測に含めない。

- 動作確認済み。Unity 6000.6.12f1 Mono、Mac Standalone 非Development、Apple M5 Pro Metal。1920×1080、12,329個で7,249,452三角形分、1フレーム25回のAPI呼び出し。起動時にフェードが残っていたため、このUnityプロジェクトの起動画面を無効にした。動的な3枚目の GodotBench/verify.png と UnityBench/verify.png を比較。背景RGBは一致し、345,832画素に差、RGB平均絶対差4.824/255。色換算やラスタライズが異なり、ピクセル一致の比較ではない。
- 計測は親担当。Unityの sample は最初の値が Update 開始時刻どうしの間隔、2つ目は行列計算までの時間。いずれもナノ秒。CHECK を付けると最終フレームに画像取得が入るので、通常計測では環境変数を設定しない。

## 計測結果

同じ素材、フルHD、Apple M5 Pro、表示あり、VSyncオフ。各プロセス先頭90フレームを除き300フレームを2回。アプリ側のフレーム間隔の平均で、GPU単体の時間ではない。

| 実装 | 固定 | 全体移動 |
|---|---:|---:|
| Unity 6000.6.12f1 Metal | 1.109 ms | 1.649 ms |
| Godot 4.7.2 Forward+ Metal | 2.505 ms | 3.033 ms |
| FGE 9e63b2246 WebGPU Metal | 6.667 ms | 6.967 ms |

更新APIを使うFGEは全体移動6.158ms（620フレーム1回、画面待ちあり）。別途行った順序反転での再計測はWindowServer停止のため中断。以後の検証条件は [表示の記録](instance-update.notes.md) を参照。各エンジンのサンプルと生ログはローカルの scratch/tomori のみに保管。
