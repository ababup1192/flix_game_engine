# joint-builder3d

鎖、吊り橋、連結したバネなど、隣り合う剛体をつなぐ列を組み立てます。

## 導入

ゲームのルートで `bin/fge plugin add joint-builder3d --example` を実行します。

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

初期化時に ID 10 から 13 の剛体を登録したとします。

```flix
let links = JointBuilder3d.chain(10, 3, (a, b) -> Joint3d.distance(a, b, 1.0));
JointBuilder3d.insert(20, links, world)
```

接続は 10–11、11–12、12–13、ジョイントの ID は 20、21、22 です。第 2 引数はリンク数です。端点を含め、剛体はリンク数より 1 個多く必要です。コールバック内で `Joint3d.withAnchors` を使えば支点をずらせます。ゲーム固有の部品をコールバックから返すこともできます。

## 注意点

`chain` は本数が 0 以下または剛体 ID が Int32 の上限を超える場合に空のリストを返します。`insert` はジョイント ID が上限を超えると元の World を返します。通常の登録は `PhysicsWorld3d.insertJoint` と同じで、有効な同一 ID の指定は置換し、不正なリンクは個別に無視します。
