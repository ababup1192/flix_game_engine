### 部品（Plugin）を足す
summary: 使い回せる部品（体力・升の移動・横スクロールの体・セーブ）をゲームへ足す手順
keywords: Kit, 行動順, 戦闘予測, ダンジョン, 成長率, 巻き戻し, scene-focus, tactical-rpg-kit, roguelike-kit, presentation-kit, 三人称, ジャンプ, 追従カメラ, third-person, ネットワーク, ネットワークゲーム, マルチプレイ, netplay, multiplayer, plugin, profile-mesh, 回転体, loft, ロフト, 断面, daylight, 夜明け, 環境光, population, 群衆, 浮遊, 部品, vitals, grid-move, grid-pick, grid-ray, 射線, 射程, platformer-body, save, セーブ, ロード, 続きから, 記録, 写す
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| ダンジョンとターン制戦闘を併用する | `bin/fge plugin add roguelike-kit --example` と `bin/fge plugin add tactical-rpg-kit --example`。部屋の抽選と行動順・戦闘予測をゲーム側で接続。成長率は stat-growth、巻き戻しは action-history。 |
| 会話・戦闘・メニューが重なる | `bin/fge plugin add scene-focus --example` で入力先とカメラを個別に選ぶ。ズームとゲージは presentation-kit。Kit の併用例は engine の `plugins/kits.md`。 |
| ネットワークゲーム・ネットワーク・マルチプレイ・オンライン対戦・netplay・multiplayer | 低帯域の入力同期は engine の `examples/netplay-demo/README.md` から。client・server・shared を一緒にコピー。shared/GameProtocol.flix に操作、shared/GameWorld.flix に固定 tick の判定を書き、サーバー確定入力を FrameBatch で配る。起動は `fge server run`。 |
| 三人称で走る・ジャンプ・追従カメラ | `bin/fge plugin add third-person --example`。開始時に `ThirdPerson.stateAt(feet, yaw)`、毎フレーム `ThirdPerson.step(world, settings, input, dt, state)`。移動は視点基準、jump は押した瞬間。カメラだけでも `FollowCamera.follow(boxes, target, yaw, pitch, distance, fovY)`。角度は rad。 |
| マス目の射線・射程を壁や対象で止める | `bin/fge plugin add grid-ray`。上下左右の `Plugin.GridRay.trace(origin, dir, limit, classify)` で、マスごとに Plugin.GridRay.Step.Pass（通過）、Plugin.GridRay.Step.Block（手前で止まる）、Plugin.GridRay.Step.Stop（含めて止まる）を選ぶ。結果の cells を範囲表示、last を終点判定に使う。進めないときは cells が空、last は始点 |
| 輪郭から3Dの形を作る | `bin/fge plugin add profile-mesh --example`。回転体は `Plugin.ProfileMesh.revolve(profile, segments, color)` に下から (高さ, 半径) を並べる。曲げる場合は `Plugin.ProfileMesh.loft(sections, segments, color)`。端は半径0で閉じる |
| 3D の動きや光をどこにつなぐか | `bin/fge plugin list` で対応を確認。`bin/fge plugin add <名前> --example` で編集用の src/*Example.flix も追加。3Dスターターでは <ゲーム>/src/Scenery.flix の build から呼ぶ。形・色・配置は自作。編集済みの例は --force でも保護する |
| 3D の夜明け・日中の空と環境光 | `bin/fge plugin add daylight --example` → `DaylightExample.build(time, sunColor, ambient)`。既存の背景を保持する。光る材質は `Scene3d.emissiveMaterial(color, intensity)` |
| 3D の群衆や浮遊物を流す・繰り返す | `bin/fge plugin add population --example` → `PopulationExample.build(mesh, material, count, position, color, motion)`。影と衝突が要らない装飾用。独自の式は MultiMesh3d.animated |
| 何があるか見る（名前・種類・1 行説明） | `bin/fge plugin list`（`engine` は engine に同梱・`copy` はゲームへ写す） |
| 足す（ゲームのフォルダで） | `bin/fge plugin add <名前>`（copy は src/Plugin/・test/ へ写し、project.json の plugins へ宣言する） |
| 足した後に確かめる | `bin/fge check` → `make test`（写したテストは単体で緑・ゲームの Mod を引かない） |
| 呼ぶ（World の step・Controls から 1 行） | `plugin add` の出力の「次: 2」の例。型・引数は `bin/fge api Plugin.<Mod>` |
| セーブ・ロード・続きからを足したい | `bin/fge plugin add save`（`Plugin.Save`。呼び方は `plugin add` の出力の「次: 2」・版の上げ方は engine の `docs/save-compat.md`） |
| 値（重力・体力・無敵秒数）を決める | ゲームの Doc に置き引数で渡す（Plugin へ直に書かない・`/wire-doc`） |
| 写した物を直したい | まず engine の `plugins/<名前>/` を直す。ゲームの写しだけ直すと、再実行で「元と違う」で止まる |
| 元と同じかを確かめる・元へ戻す | `bin/fge plugin add <名前>`（一致なら「済み」・違えば差を出して止まる）・戻すなら `--force` |
| 写し先が詰まる（mod の二重・同名ファイル） | 止まった行のファイルを見る。ゲームの mod が `Plugin.<Mod>` を名乗っていないか |
