# plugins

ゲームへ足して使う部品の置き場。engine の一部ではなく、`bin/fge plugin add <名前>` でゲームへ写す。

## 目的から選ぶ

ゲームのフォルダで `bin/fge plugin list` を実行すると、分類と導入コマンドを確認できます。各リンク先に API、依存関係、制約、サンプルとテストがあります。

### Core　計算や状態の更新に使う小さな部品

[action-graph](action-graph/README.md)、[action-input](action-input/README.md)、[action-history](action-history/README.md)、[aim-pick](aim-pick/README.md)、[drivetrain](drivetrain/README.md)、[grid-level](grid-level/README.md)、[grid-move](grid-move/README.md)、[grid-pick](grid-pick/README.md)、[grid-ray](grid-ray/README.md)、[hit-stop](hit-stop/README.md)、[influence-map](influence-map/README.md)、[joint-builder3d](joint-builder3d/README.md)、[message-page](message-page/README.md)、[netplay-core](netplay-core/README.md)、[param-sweep](param-sweep/README.md)、[physics-grab3d](physics-grab3d/README.md)、[profile-mesh](profile-mesh/README.md)、[scatter](scatter/README.md)、[scene-focus](scene-focus/README.md)、[spline-sweep](spline-sweep/README.md)、[stat-growth](stat-growth/README.md)、[toast-queue](toast-queue/README.md)、[turn-gauge](turn-gauge/README.md)、[utility-ai](utility-ai/README.md)、[vitals](vitals/README.md)

### Feature　ゲームの機能をまとめた部品

[auto-skip](auto-skip/README.md)、[backdrop](backdrop/README.md)、[backlog](backlog/README.md)、[breakable3d](breakable3d/README.md)、[conversation](conversation/README.md)、[daylight](daylight/README.md)、[gait-motion](gait-motion/README.md)、[mesh-motion](mesh-motion/README.md)、[netplay-server](netplay-server/README.md)、[platformer-body](platformer-body/README.md)、[population](population/README.md)、[portraits](portraits/README.md)、[rig2d](rig2d/README.md)、[save](save/README.md)、[save-slots](save-slots/README.md)、[studio3d](studio3d/README.md)、[surface-reaction](surface-reaction/README.md)、[tactical-ai](tactical-ai/README.md)、[third-person](third-person/README.md)、[trade](trade/README.md)、[water-surface](water-surface/README.md)

### Kit　複数の部品を組み合わせた実装

[assembly-kit](assembly-kit/README.md)、[novel-stage](novel-stage/README.md)、[presentation-kit](presentation-kit/README.md)、[roguelike-kit](roguelike-kit/README.md)、[rpg2d-kit](rpg2d-kit/README.md)、[tactical-rpg-kit](tactical-rpg-kit/README.md)

[Kit を組み合わせる](kits.md) に、入力・時計・カメラの優先順とテスト手順をまとめています。

たとえば、戦闘の行動順を表示するなら `bin/fge plugin add turn-gauge --example` で導入し、`src/TurnGaugeExample.flix` の `previewIds` にゲージのコスト、表示人数、ユニット一覧を渡します。攻撃演出には `hit-stop` を追加できます。会話シーンをまとめて導入するなら `novel-stage` で必要な6個も一緒に入ります。

分類は [categories.json](categories.json) で管理します。分類によって依存関係やコピーの方式は変わりません。

[3D モデルの鑑賞、撮影と駆動系の検証](../docs/studio-workflow.md) に、カメラの設定例と加速の総当たりテストがあります。

## 道具

- `bin/fge plugin list` — 名前・種類（`engine` / `copy`）・分類・summary
- `bin/fge plugin check` — 全部の `plugin.json` を検査（知らない scope 名・requires の循環と未宣言・`code` の値・フォルダ名・置き方）
- `bin/fge plugin add <名前> [--example] [--force]` — ゲームのフォルダで流す。`requires` の親も同じ流れで足し、`project.json` の `plugins` へ宣言する
  - `code: copy` — `src/Plugin.flix`（無ければ）・`src/Plugin/**`・`test/**` を元のバイトのまま写す。先に在って元と違う物があれば、何も書かずに止まる（`--force` で元へ戻す）
  - `code: engine` — 宣言だけ（src は engine に入っている）
  - `--example` は list に表示される部品だけ。ゲームが編集する `src/<名前>Example.flix` も写す。例の変更は `--force` でも上書きしない。部品だけを更新する時は `--example` を外す。

## 制作開始時の候補

新規制作は `bin/fge plugin list brief` で全分類の概要をまとめて確認できます。

`bin/fge plugin list kit` → `bin/fge plugin list feature` → `bin/fge plugin list core` の順で不足分だけ調べます。末尾に検索語を付けると名前と概要を部分一致で検索します。候補の使い方と依存は `bin/fge plugin info <名前>` で確認できます。

### 関連する部品

`bin/fge plugin info <名前>` の「関連（任意）」は、追加の要件があるときだけ組み合わせる候補です。例えば、移動と衝突だけなら platformer-body で足ります。技が競合し、中断の優先順位を制御するなら action-graph を検討します。

`plugins/related.json` で導入元ごとに `name` と利用条件 `when` を最大3件指定します。自動導入する依存は従来通り `requires` にだけ指定します。循環する関連は許容し、一覧表示や導入時にはたどりません。`bin/fge plugin check` で未知の名前、自己参照、重複、必須依存との混同、空の条件を検査します。

## 接続例を設計・検証する

`plugins/<名前>/example.flix` にゲーム側の mod を1つ置く。例として `grid-move` なら `GridMoveExample`。先頭の `// ` 行は導入時に表示する。接続先、初期化のタイミング、必要な値の作り方を書く。形や色、配置、速度、背景など作品を決める値は呼び手に渡す。3Dスターターの Scenery.build ではレイヤーを一度作り、各フレームにリストの順で適用する。別の部品が作った配置や背景を維持する。

部品が2〜3個増えたら次を1周する。

1. 単体と併用を確認。各プラグインの単独導入と全件の併用は `bash testdata/plugin-composition/check.sh templates/game-starter-3d` で検査します。依存ファイルを解決済みのゲームを指定してください。併用だけを試すには末尾に `--combined` を付けます。通信テストにはローカルソケットが必要です。新しい組み合わせにもテストを足す。
2. まず上位モデルの低推論に、配布部品と最小限のモデリングで手本を作らせる。手本のコードや画像を渡さずに、同じお題・時間枠で下位モデルにも作らせる。下位モデルの改善前後は同じモデル・推論設定・時間枠で、独立した新規ゲームを2本以上作る。用途と画風を変え、API名や手法を指示しない。例えば自然物の往復と工業製品の循環。次の周では未使用のお題も入れる。
3. 発見、導入、呼び出し、実画面で要件が成立したかを別々に記録。他の手段で達成しても成功。開始直後と数秒後の画面で輪郭、動き、配色、背景、視点を比べ、スターター由来の共通点と例由来の共通点を分ける。性能は同条件で測れた値だけ記録する。
4. 最初につまずいた箇所を1つ選び、型、部品、案内のどこを直すか決める。完成済みの絵を例に足さず、初回の成果物を保存し、同じお題を新しい会話で再試行する。少数の試行で効果を断定しない。

手順は `bin/fge guide plugin`。

## 入れた後

1. `bin/fge check` と `make test` を流す。テストは 1 つずつ足しても緑になる形で書いてある（ゲームの Mod を引かない）。
2. 呼ぶ 1 行を World・Controls へ書く（`plugin add` の出力の「次」に `usage` の例が出る）。
3. 値（重力・体力など）は部品へ直に書かず、ゲームの Doc から引数で渡す。
4. 写した物は直さない。直すなら先に engine の `plugins/<名前>/` を直す（ゲームだけ直すと再実行で「元と違う」で止まる）。

## plugin.json の欄

`name`・`summary`・`code`（`copy` = 写して使う）・`uses`・`requires`・`engine`（動く engine の版。空は問わない）・`usage`（任意。呼び方の 1 行の例）。

## 一覧

- `breakable3d` — ジョイントの破断。荷重の絶対値と制限を超え続けた時間で判定する。
- `joint-builder3d` — 連続した剛体を鎖や吊り橋にするジョイント列の生成と登録。
- `physics-grab3d` — 剛体の一点を掴み、ドラッグ先へバネと減衰で引く。
- `aim-pick` — 視線やカーソルの先の 3D の物を 1 つ選ぶ。線が外れても近い角度なら拾い、隠れた物と届かない物は選ばない。
- `daylight` — 3Dの屋外照明。配色を変更でき、背景と影の設定は保持。
- `population` — 装飾用の群れの移動と浮遊。位置、回転、縮尺、色と個体数を渡し、Viewでは時刻だけを更新。

- `vitals` — 体力と無敵時間
- `grid-move` — 升目の移動と箱押し
- `grid-pick` — 升目のカーソル・範囲・経路
- `platformer-body` — 重力・ジャンプ・すり抜け床
- `save` — セーブ・ロード・続きから・名前付き保存・削除（版つきの包み・古い版の控え・未来の版を上書きしない）。値 ⇔ JSON の 2 関数の書き方の例は `save/test/TestPluginSave.flix` の `toJson`・`fromJson`（`JsonCodec.encodeObject`・`expectObject`・`intOr`）
- `save-slots` — セーブ枠（手動・オート・クイック）・ページ・上書き/削除の確認・最新枠取得・サムネ同時削除
- `conversation` — Yarn の会話進行（字送り・ルビ・選択肢・コマンド・待ち・`Silent` 当て直し・ブックマーク保存）
- `backlog` — 会話履歴・既読（表示前既読判定 `lastWasRead`）・1 つ戻る・任意行への巻き戻し
- `auto-skip` — 会話のオート送りと既読スキップ（選択肢停止・未読停止・演出待ち中は待機）
- `message-page` — メッセージウィンドウの頁（ADV・NVL・頁に入るか・行ごとの字の倍率・`<<text>>` の引数の表）。conversation に頼らない純粋な関数
- `portraits` — 立ち絵と小物の層（出す・替える・消す・遅れて消す・話し手を前へ・聞き手を暗く）・Doc の標準の欄の読み・セーブの Json・`<<show>>` `<<hide>>` の引数の表。描く物は持たず view で描く元の一覧を返す。conversation に頼らない
- `backdrop` — 背景の層（今と前の 2 枚を重ねて切り替える・時間帯の grade・Doc の標準の欄の読み・セーブの Json・`<<bg>>` の引数の表）。描く物は持たず view で今・前・重ねの進みを返す。conversation に頼らない
- `novel-stage` — 画風・画面比に依存しないノベル舞台の接着プラグイン（上記 6 プラグインの合成・標準コマンド配線・ライブエディタ自動接続 `attachLive`）。描く物は持たず `ViewModel` だけ返す
- `rig2d` — Live2D 不要・外部 JAR 不要の純粋 Flix 2D 立ち絵リグ（マルチレイヤー FK/LBS・3D 軸回転プロジェクタ・3×3 ベジェ曲面ワープ・減衰バネ物理・自動瞬き／リップシンク・スロット差し替え）。デモは `examples/rig2d-demo/`
- `netplay-core` — 決定論マルチプレイ共通プロトコル（FrameBatch / Snapshot バイナリワイヤ・seq 検証・drop 計測・純粋中継器）。JVM / TeaVM Wasm 両対応
- `netplay-server` — GPU ゼロの汎用決定論マルチプレイサーバー（RFC 6455 WebSocket・固定刻みループ・Snapshot 配信・FrameBatch 一斉配信・slow drop・/health）。`requires: ["netplay-core"]`。見本・コピー元は `examples/netplay-demo/`

## 3Dで同じメッシュを動かす

`bin/fge plugin add population` で追加する。例は始点から8mを4秒ごとに往復する装飾。`Population.Motion.Loop` は終点から始点へ瞬間移動するので、両端を隠せるときに使う。物理や当たり判定が必要な物はゲームの状態から位置を決める。

```flix
use Plugin.Population
use fge::{Color, Mesh3d, MultiMesh3d, Scene3d, Vec3}

def patrol(mesh: Mesh3d.Mesh3d, n: Int32): MultiMesh3d.Animation[Float64] =
    Population.animate({
        mesh = mesh, count = n,
        material = Scene3d.emissiveMaterial(Color.rgb8(255, 192, 80), 1.4),
        place = i -> Population.at(Vec3.v3(-4.0, 1.0, Int32.toFloat64(i) * 0.4)),
        color = _ -> Color.rgb(1.0, 1.0, 1.0),
        motion = Population.Motion.Shuttle(Vec3.v3(8.0, 0.0, 0.0), 0.25),
        bob = Some({amplitude = 0.08, frequency = 0.5})
    })
```

3Dスターターでは `Level.build` で `patrol(mesh, n)` を一度だけ呼び、戻り値を `Built` の `sample` に保存する。
`SceneView.sceneOf` では `{multiMeshes = v#level#sample(v#t) :: scene#multiMeshes | scene}` の形で既存のリストに加える。
既定は同時発進。`{phase = 0.25, scale = 1.5 | Population.at(p)}` で移動を1/4周進め、1.5倍にする。
上下動は `bob = None` で外せる。上下動の位相は配置の `bobPhase` で独立に指定できる。
風や波で頂点を動かす材質と併用すると同じ式をCPUで計算する。書き出しの前に `bin/fge run` で実際の場面を通し、`web/shader-variants.json` を更新する。このPluginには v0.133.0 以降の MultiMesh3d.animated が必要。

## 3Dの屋外照明と背景を組み合わせる

`bin/fge plugin add daylight` で追加する。2D用の fge.Daylight との混同を避けるため、次の例ではフルネームを使う。

```flix
let dawn = Plugin.Daylight.preset(Plugin.Daylight.Time.Dawn);
let light = Plugin.Daylight.lighting({ambient = Color.rgb8(96, 105, 165) | dawn});
scene |> light
```

設定を読むときに `light` を保存し、毎フレームは場面に適用する。平行光の色・強さと環境光・hemisphereを更新する。
影の設定、霧、トゥーンの段数、点光源は維持する。既存の空、背景色、背景用の環境マップがある場合は空を追加しない。
既存の空に太陽があれば、その方向を `ray` より優先する。別の処理が平行光や環境光を変更する場合は、最後の設定が優先される。
天候による色の変化は `lighting` に渡す設定にまとめると、適用順に依存しない。

開発時の再検査はリポジトリの根で `bash testdata/plugin-composition/check.sh <依存を取得済みの3Dゲーム>`。一時ディレクトリで単独2通りと併用を確認し、指定したゲームには書き込まない。

## ノベルとしてそろえる

標準構成をまとめて繋ぐなら `bin/fge plugin add novel-stage` で 6 プラグイン（`conversation` ＋ `backlog` ＋ `auto-skip` ＋ `portraits` ＋ `message-page` ＋ `backdrop`）とライブエディタ接続口（`Plugin.NovelStage.attachLive`）を一度に入れられる。
個別に組み合わせたい場合は各プラグインを個別に足し、以下をゲーム側で繋ぐ:
`hooks#command` で `<<show>>` `<<hide>>` は `Portraits.…OfArgs`・`<<bg>>` は `Backdrop.cueOfArgs`・`<<text>>` は `MessagePage.styleOfArgs`・`<<window nvl|bottom|off>>` は `MessagePage.withMode`（Mode の Adv・Nvl・Off）・`<<window clear>>` は `MessagePage.clear` へ振り分け、
`hooks#line` で `Backlog.recordLine` の後に `MessagePage.show(fits, MessagePage.withRead(Backlog.lastWasRead(w), 行), w#page)` と `Portraits.withSpeaker`。
`hooks#snapshot` と `hooks#reset` は `Portraits.markToJson`・`Backdrop.markToJson`・`MessagePage.toJson` を 1 つの object に合わせ、戻す時は各 `…Or` で読む（Silent の流し直しでは `Backdrop.settle`・`Portraits.settle`）。
環境音と画面エフェクト（fx）は名前の字 1 つなのでプラグインにせず、World に `ambience = String`・`fx = String` を持って `<<audio>>` `<<fx>>` で替える。
揺れは `CameraRig.addTrauma` と `CameraRig.tick`、フラッシュは `flash = Float64` を毎フレーム減らす値（Silent の流し直しでは起こさない）。値（減る速さ・揺れの大きさ）はゲームの Doc から。

## 決めなかった候補

- `menu`（選択肢のカーソルと窓の重なり）— 窓の重なりは各ゲームの `Phase` の enum で足りていて困った跡が無く、重ね方の半分は見た目の決め。カーソルの本体は `UiMenu.moveCursor` と同じ 1 行。長い一覧の巻き取り・選べない項目が要るゲームが出たら小さく作る。

三人称の移動とカメラの設定例は [third-person](../docs/third-person.md) を参照。

## プロシージャルメッシュと変形

- [spline-sweep](spline-sweep/README.md) は曲線に沿ったチューブ、制御格子の細分化、変形、軸に沿ったボーンウェイトを生成します。
- [mesh-motion](../docs/mesh-motion.md) は名前付きモーフの合成と補間、まばたき、ボーンの揺れ、薄い面のマテリアル設定を提供します。

### 複数の責務から候補を絞る

`bin/fge plugin recommend "行動順の予測" "被弾後の無敵時間" "商品と在庫の更新"`

1引数に1つの責務を渡す。全宣言の名前と概要を対象に、出現文書数の少ない文字列を重視する。各責務の1位を順に出してから2位以降を補い、重複を除いて引数の数＋2件まで表示。候補には誤一致もある。導入前に info で用途と依存を確認する。新規プラグインの検索用辞書や外部サービスは不要。

[方式の比較と限界](../docs/plugin-selection.md)

### 共通の選定手順

`fge new` はテンプレートの初期構成とソースの指紋を `.plugin-baseline.json` に記録する。初期状態の検証はそのまま通る。ゲームのルートで次の順に実行する。

1. `bin/fge plugin list brief` で全概要を読む。末尾のIDを使う。
2. `bin/fge plugin plan <ID> rpg2d-kit=探索済み地形 trade=店の在庫更新` で直接使う部品をまとめて選ぶ。初期構成と自動依存は省略可。追加なしの例は `bin/fge plugin plan <ID> none=標準描画だけで完結`。選定変更時は計画を全件置き換える。
3. 実装に進むときは `bin/fge plugin info trade` と `bin/fge plugin api trade` で必要な説明と公開宣言を確認する。api の名前の後に語を指定すると宣言を絞れる。配布元の宣言を読むのでゲームで改造したコードは refactor outline で確認する。
4. `bin/fge plugin add trade` で導入し実装に接続する。選定した残りの部品も同様に進める。
5. `bin/fge plugin audit` でゲームの src からの直接参照を確認する。テストと src/Plugin 配下は集計外。自動依存や間接参照は直接参照ゼロでも正常な場合がある。`--record` を付けると選定理由と参照数を plugin-audit.json に保存する。実行時の利用や動作合格を保証する記録ではない。

選定理由は plugin-plan.json に残る。初期記録と一緒にバージョン管理する。既存ゲームでは初めて plan を実行したときから有効。機能追加や宣言変更で一覧IDが変わったら再選定する。プラグイン作者は必要に応じて plugin.json に短い説明 brief と、管理が重複し得る責務名の配列 shared を指定できる。同じ shared を持つ部品は plan で注意を表示する。

未記録・理由なし・ID不一致・計画外の追加は共通CLIで検出する。判定箇所は add の書き込み前、check のキャッシュ利用前、precommit の開始時。計画前に src の Flix ファイルが変わると check と precommit で停止する。AIの思考、手動編集、直接のコンパイラ起動を拘束するものではない。GEMINI.md は新規配布時に AGENTS.md を参照し、既存の独自ファイルは保持する。
