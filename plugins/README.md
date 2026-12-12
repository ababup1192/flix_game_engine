# plugins

ゲームへ足して使う部品の置き場。engine の一部ではなく、`bin/fge plugin add <名前>` でゲームへ写す。

## 道具

- `bin/fge plugin list` — 名前・種類（`engine` / `copy`）・summary
- `bin/fge plugin check` — 全部の `plugin.json` を検査（知らない scope 名・requires の循環と未宣言・`code` の値・フォルダ名・置き方）
- `bin/fge plugin add <名前> [--force]` — ゲームのフォルダで流す。`requires` の親も同じ流れで足し、`project.json` の `plugins` へ宣言する
  - `code: copy` — `src/Plugin.flix`（無ければ）・`src/Plugin/**`・`test/**` を元のバイトのまま写す。先に在って元と違う物があれば、何も書かずに止まる（`--force` で元へ戻す）
  - `code: engine` — 宣言だけ（src は engine に入っている）

手順は `bin/fge guide plugin`。

## 入れた後

1. `bin/fge check` と `make test` を流す。テストは 1 つずつ足しても緑になる形で書いてある（ゲームの Mod を引かない）。
2. 呼ぶ 1 行を World・Controls へ書く（`plugin add` の出力の「次」に `usage` の例が出る）。
3. 値（重力・体力など）は部品へ直に書かず、ゲームの Doc から引数で渡す。
4. 写した物は直さない。直すなら先に engine の `plugins/<名前>/` を直す（ゲームだけ直すと再実行で「元と違う」で止まる）。

## plugin.json の欄

`name`・`summary`・`code`（`copy` = 写して使う）・`uses`・`requires`・`engine`（動く engine の版。空は問わない）・`usage`（任意。呼び方の 1 行の例）。

## 一覧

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
