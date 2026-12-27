# 入力・当たり・物理

> [docs/module-index.md](../module-index.md) の分野の 1 つ。1 行 = 1 件で、`make module Q=<語>` が行ごとに引く。
> 型と引数は `make api Q=<名前>`、使い方は `engine_world/src/<名前>.flix` 冒頭の doc。

## やりたいこと → モジュール

| やりたいこと | モジュール |
|---|---|
| つかむ・ドラッグ・払う（スワイプ・フリック）・長押し・叩く（タップ）をマウスや指で読む（品を引いて落とす・地図を引く・引いて飛ばす・カードを場へ出す） | Pointer（World に `Pointer.State` を置き、毎コマ `Pointer.step(Pointer.defaults(), frame, state)` → 出来事の列。指の下の部品は `startKey` / `overKey`・鍵は `Ui.key`・素通しにしない板は `Ui.blockPointer`） |
| ホイールの生 delta を目盛りにまとめる | InputMap（wheelSteps） |
| 重なり判定・物理（2D） | Collision / Physics2D |
| 2D の剛体を積む・転がす・押し合う（円・箱・凸多角形・摩擦・跳ね返り・眠り。JVM と wasm で同じ結果・巻き戻せる） | PhysicsWorld2d + RigidBody2d + Collider2d・App.addPhysics2d で回す（docs/physics.md） |
| 3D の剛体（箱・球）を積む・転がす・押し合う（摩擦・跳ね返り・眠り。JVM と wasm で同じ結果・巻き戻せる） | PhysicsWorld3d + RigidBody3d + Collider3d・App.addPhysics3d で回す（読むのは bodyOf・bodies、描くのは interpolatedPoseOf） |
| 3D の固定・モーター制御・過負荷による破断 | Joint3d.fixed / hinge / slider、PhysicsWorld3d.setMotorSpeed / setMotorMaxEffort、距離・ロープ・バネの破断は breakable3d |
| 3D の質量・密度、バネ・ロープ・距離拘束 | RigidBody3d.withMass / withDensity、Joint3d.spring / rope / distance と PhysicsWorld3d.insertJoint（docs/physics.md） |
| 2D の剛体が触れた・離れた・領域に入った・出たを読む（合わさる積み物・ゴールの領域） | CollisionEvent2d・SensorEvent2d（App.addPhysics2d の onEvents で受けて Emit.Events に積む） |
| 2D の剛体の世界へ光線を飛ばす・点の下の体を引く | PhysicsWorld2d.castRay / queryPoint |
| 剛体の摩擦・跳ね返り・密度を名前で決め、Doc の読み直しで効かせる | PhysicsMaterial + PhysicsWorld2d.withMaterials（Doc は PhysicsDoc2d） |
| 3D の部屋を一人称で歩く（壁で止まる・段差を上る・坂・落ちる・扉に押される） | CharacterBody3d.moveAndSlide（箱は engine の CollisionShape3d.boxOfNode → CollisionWorld3d.build・docs/scene3d.md の「一人称で歩く」） |
| 3D の部屋の見た目と当たりの食い違い（見えない壁・見えるのに通れる物・外へ抜ける穴）をテストで止める | Scene3dCheck.check（docs/scene3d.md の「置いた物と当たりの食い違いを調べる」） |
| 当たり判定を JSON で宣言する | HitDoc + Hit |
| キーが押された瞬間を取る | InputEdge |
| 複数キーを 1 つの操作にまとめる（WASD と矢印の両対応） | InputMap |
| 円・箱の形どうし（点は幅高 0 の箱）の重なりを聞く（接するのは外） | Hit.overlaps |
| テスト用の入力フレームを組む | App.frameOf |
| パッドのスティックで 360 度に動かす・右スティックでカメラを回す | `frame#leftStick` / `frame#rightStick`（長さ 0..1・右が +x・上が +y・遊び 0.18 を外した値・小数 4 桁・パッドが無ければ (0, 0)・1 台目だけ）。上下左右のキーへの読み替え（GamepadMap.table）も今までどおり残る。キーボードからスティックの値は作らない（ゲームの側）・flow は `lstick=x,y` `rstick=x,y` |
| スマホのブラウザで、画面にスティックを出して 360 度に動かす | project.json の `web.virtualPad.stick: true`（左のゾーンに指を置いた所が中心・値は実機のパッドと同じ `frame#leftStick` に入る・`dpad` とは一緒に書けない・`buttons` とは一緒に使える・docs/startup.md の「画面のスティック」）。canvas の指の位置から自前で作らない |
| 一人称でマウスを動かして視点を回す（FPS のように・カーソルを窓にキャプチャする） | App.withMouseCapture + frame#mouseDelta（下の「一人称の視点」） |
| 右クリック・中ボタンを読む | frame#mouseClickedButtons（押した瞬間）・frame#mouseButtons（押している間）。mouseDown・mouseClicked は左だけ・flow は `mouse=right` |
| 窓がフォーカスを失った・取り戻したのを知る | frame#windowFocused |
| 遊んだ通りに再生して、最初に食い違ったフレームを指す | Flow.Record（DEBUG の起動で自動・`make flow FLOW=debug/flow-record/latest.flow`・指紋は App.withFingerprint） |
| 実機の記録が画面なしの再生と同じ World になるか（決定性の門） | engine の `make determinism`・World 全体の要約は WorldHash（`expect world=`）・外の値は App.withWorldSummaryMask（docs/flow.md） |
| 描き出しの場面と同じ World から実機で開く | App.withShots（`<ゲーム>/src/Shots.flix`）+ `SHOT=<場面> make run`（docs/flow.md） |
| e2e のテスト・動画の手順を 1 行 1 手で書いて画面なしで流す（待ちは問いが立つまで・失敗は行番号つき） | Flow（App.withFlow の表・`make flow FLOW=e2e/x.flow`・`bin/fge flow check`。実例: `templates/game-starter/e2e/walk.flow`） |
| でたらめなキー・マウス操作で「どう遊んでも崩れない決まり」を確かめる（性質テスト）・画面なしで実機と同じ経路を流す | PropertyTest（forAll / generate / firstBroken）+ App.trace（`App.trace` の実例: `templates/game-starter/test/TestSound.flix`） |
| キーコンフィグ・リマップ・アクションマップ（Godot InputMap・Unity Input System・GetKey） | InputMap / InputEdge |
| ゲームパッド・コントローラー（gamepad・joypad・振動以外のボタンとスティック） | GamepadMap / InputMap |
| タッチ操作・スワイプ・仮想パッド（touch・virtual joystick） | InputMap / InputEdge |
| OnTriggerEnter・Area2D・センサー・当たりイベント（領域に入った・出た） | SensorEvent2d / CollisionEvent2d |
| 円・箱・矩形の重なり（hitbox・overlap・AABB）を聞く | Hit / Rect2 |
| CharacterBody2D・CharacterController・move_and_slide・壁で止まる・ジャンプ（キャラクターの移動と当たり） | CharacterBody3d / PhysicsWorld2d |
| 重力で落とす・剛体（RigidBody2D / Rigidbody2D） | PhysicsWorld2d / PhysicsWorld3d |
| 遊んだ操作を録る・リプレイ・画面録画・動画を撮る・スクリーンショット | Flow（Flow.Record）/ App.Headless |
| ユニットテスト・スナップショットテスト・ヘッドレス・プロパティテスト（画面なしで流す） | Flow / PropertyTest / App.Headless / WorldHash |

## モジュール 1 行紹介

- **KeyRepeat** — 押し続けたキーの繰り返し（押した時に 1 回、少し待ってから一定の間隔）。向き（`Dir4`）を入れれば上下左右を 1 つで扱う。
- **CharacterBody3d** — 3D の部屋を一人称で歩く体（Godot の CharacterBody3D・Unity の CharacterController）。足元の点と足の着き方だけを持ち、向き・足音はゲームが持つ。壁は向きのある箱。
- **Scene3dCheck** — 3D の部屋の見た目（置いた物）と当たり（CollisionWorld3d）の食い違いと外への抜け穴を、ゲームのテストが 1 行で調べる。
- **Physics2D** — 物理を「積分・検出・反射・分離」の 4 つの純関数に切り出して合成する。
- **PhysicsWorld2d** — 2D の剛体の物理の World（不変の値・Box2D の b2World）。体の id は EntityId。
- **PhysicsWorld3d** — 3D の剛体の物理の World（不変の値・箱と球・soft step・眠り）。体の id は EntityId。読み出しは bodyOf・bodies。
- **Joint3d** — 2 体のローカルアンカー間の固定・ヒンジ・スライダー・距離拘束・バネ・ロープ。
- **RigidBody3d** — 3D の剛体の作り（Dynamic・Fixed・向きは Quat。Quat.fromAxisAngle で角度から作る）。
- **Collider3d** — 3D の剛体の形（箱・球）。
- **RigidBody2d** — 2D の剛体の作り（Dynamic・Kinematic・Fixed・向きは Rot2）。
- **Collider2d** — 剛体の中の形（円・箱・凸多角形）と材質の名前・sensor・当たり層・重さ。
- **PhysicsMaterial** — 剛体の材質（摩擦・跳ね返り・密度）。
- **CollisionEvent2d** — 2D の剛体の当たり始め・離れた（removed の印つき）。
- **SensorEvent2d** — sensor の形に体が入った・出た。
- **Collision** — たくさんの物体の中から、実際に重なっている組を見つけて返す。
- **Hit** — JSON で宣言した形（円・箱の列）で「触れているか」だけを聞く照会専用の判定。
- **HitDoc** — 当たりの形の宣言（hitbox.json）を読む codec。欠け・間違いは位置付きで断る。
- **InputEdge** — キーが「今まさに押された瞬間」か「押しっぱなし」かを見分ける。
- **InputMap** — 生のキーを「操作の意図」へ写す表。同じ意図に複数キーを並べられる（WASD と矢印の両対応など）。
- **Flow** — 1 行 1 手の手順書（e2e/<名前>.flow）を実機と同じ 1 フレームの経路（App.traceFrame）で流す。e2e のテスト・動画の手順・遊んだ記録の再生（docs/flow.md）。
- **Flow.Parse** — flow の読み手。全部の行を読み、読めない行を行番号と近い名前の案つきで全部返す（Go の bin/fge flow check と同じ文面）。
- **Flow.Cli** — flow を画面なしで流す headless の入口の中身（ゲームの E2e.play・E2e.vocab が呼ぶ。make flow / flow-vocab）。
- **Flow.Record** — 遊んだ記録を flow と同じ文法で書く（DEBUG の起動が debug/flow-record/latest.flow へ。F8 のチケットに record.flow の写し）。
- **WorldHash** — 値（World）の中身を丸ごと辿る SHA-256（record は欄の名前の順・Lazy と JDK の物は見ない）。記録の最後の `expect world=` と、食い違った時の部分ごとの字（partsOf）。
- **PropertyTest** — 種で決まるでたらめな入力の列（キー・マウス・ホイール）を App.traceFrame で流し、決まりが崩れた最初の種とフレームを探す（property-based testing）。

## 一人称の視点（マウスを窓にキャプチャする）

FPS のようにマウスを動かした量で視点を回すときは、カーソルを窓にキャプチャする（Godot の `MOUSE_MODE_CAPTURED`・Bevy の `CursorGrabMode::Locked`）。

- **宣言**: `App.withMouseCapture(w -> w#looking)` で毎フレーム「キャプチャしたいか」を World から返す。App は値が変わったフレームだけ当てる。系の中で `Platform.Window.setMouseCaptured` を呼ばない
- **動き**: キャプチャしている間は矢印が消え、窓の端で止まらずに `frame#mouseDelta`（design px・右と下が正）に出る。yaw と pitch はこれに感度を掛けて回す。
  `frame#cursor` はキャプチャした時の位置で止まり、`mouseMoved` は偽になる（UI のホバーを狂わせない）。左ドラッグの差（`cursor#x - 前の x`）で回さない
- **慣習**: 窓をクリックしたらキャプチャ、Esc で放す。放した状態の Esc で終わる（確かめる）。Esc を放すのに使うなら `App.quitWhen` で既定の「Esc のエッジで終わる」を外す。
  放すと矢印はキャプチャする前の位置に戻る（GLFW の決まり。止めていた `frame#cursor` と同じ所）
- **フォーカス**: 窓のフォーカスが外れると OS が放し、戻るとキャプチャし直す（App は触らない）。`frame#windowFocused` で分かる。
  キャプチャを切り替えた拍・フォーカスが戻った拍の `mouseDelta` は 0（跳んだ量で視点が回らない）
- **F8**: 止めている間は放し（矩形を囲える）、再開した拍に宣言を当て直す。Studio の「止める」も同じ道を通る
- **感度と上下反転は Doc へ**（`walk.kind.json` など）。調整のたびにビルドしない
- **台本とテスト**: flow の `at=` と PropertyTest の cursor の動きは、前のフレームとの差が `mouseDelta` に入る（画面なしでも視点が回る）。CPU の描き出しは 0

