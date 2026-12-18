# 3D の群れの CPU 負荷を測る

リポジトリの根で一度に 1 つずつ実行する。Python 3 と bin/flix が必要。ゲームやエンジンのソースを変更せず、一時ディレクトリ内で測る。

```sh
root=$PWD
work=$(mktemp -d)
export FLIX="$root/bin/flix" JAVA_TOOL_OPTIONS='-XX:ActiveProcessorCount=3 -Xmx2500m'
cp -R engine/src engine/flix.toml "$work/"
cp testdata/population-load/Visible.flix "$work/src/"
(cd "$work" && python3 "$root/testdata/population-load/visible.py")
```

曲線の計測は、依存取得済みのゲームの flix.toml、lib と今回のプラグインを一時ディレクトリに用意する。下の例では琥珀街道の 0.140.1 を使用。

```sh
game="$HOME/flix-games/amber-caravan"
route=$(mktemp -d)
mkdir "$route/src" "$route/test" "$route/lib"
cp "$game/flix.toml" "$route/"
cp -RL "$game/lib/external" "$game/lib/github" "$route/lib/"
echo '{}' > "$route/project.json"
cp testdata/population-load/RouteLoad.flix "$route/src/"
(
  cd "$route" || exit 1
  "$root/bin/fge" plugin add population --engine "$root"
  "$root/bin/fge" plugin add spline-sweep --engine "$root"
  python3 "$root/testdata/population-load/visible.py" RouteLoad.measure
)
```

出力は個体数、条件、1回あたりのマイクロ秒、最後のバッチの検算値。100万体分ずつ12バッチ、先頭5バッチを除く7バッチの中央値。標準出力を受け取った間隔を単調時計で測る。初期化、GPU転送、描画は対象外。個体数250の群れは単一ブロックで除外判定を省略する。

| 条件 | 内容 |
|---|---|
| 0 | 全ブロックが可視、個別色あり |
| 1 | 前半のブロックが可視、個別色あり |
| 2 | 1ブロックおきに可視、個別色あり |
| 3 | 前半のブロックが可視、個別色なし |
| 4 | 256区間の曲線を等間隔で移動。平行移動の行列を作り、最終ブロックの位置を読む |

条件0〜3は描画前の visibleBlocks だけを切り出し、視錐台の代わりに X 座標から残すブロックを選択する。各バッチの検算は残った個体数と末尾の赤成分の合計。色順・末尾・元データの保持は TestMultiMesh3d で検査する。
