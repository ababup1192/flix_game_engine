# データと保存（Doc の読み込み・知らせ・セーブ・履歴）

> [docs/module-index.md](../module-index.md) の分野の 1 つ。1 行 = 1 件で、`make module Q=<語>` が行ごとに引く。
> 型と引数は `make api Q=<名前>`、使い方は `engine_world/src/<名前>.flix` 冒頭の doc。

## やりたいこと → モジュール

| やりたいこと | モジュール |
|---|---|
| 巻き戻し・リプレイ・履歴 | Worldline |
| セーブ・ロード | SaveManager / Persistence |
| セーブに版を付け、古い版を今の形へ書き換えて読む・上書き前の控え・古いセーブの見本を読むテスト | SaveFormat（決まりは docs/save-compat.md） |
| Doc の一覧を一覧表 1 枚にし watchFile・一括リロード・表示中バッジを導出 | DocTable |
| Doc・アトラス・シェーダーを World の外に持ち、読み直しの時だけ替える | Resources（`With[res, w]`・`reloadRow`。手本 templates/game-starter/src/Res.flix・templates/tidepool-starter/src/Res.flix・templates/sound-novel-starter/src/Res.flix） |
| Doc を fail-open で読む（読めない・壊れは既定値へ） | DocJson.loadOr / decodeObject |
| Doc の欄を 1 欄 1 行で宣言し、読む・schema・既定値・範囲をそこからだけ作る・出した Doc と schema をテスト 1 本で照らす | DocSpec（make・loadOr・checkFiles・writeSchemas）/ DocField（float・int・bool・text・hex・rgb・vec2・choice・record（入れ子 1 段）・range）。手本 templates/hd2d-starter/src/TownLook.flix・engine の Water3d.Internal.Doc |
| 既定値で続けたことを 1 行知らせる（純粋な関数の中から） | Log.fellBackThen / warnThen / warnAllThen（`let _ = Log.warn(..)` は消える。docs/error-handling.md の決まり 3） |
| リソース JSON の形（型・必須・既定値）を公式スキーマ方言で宣言する | Schema（実例: `templates/tidepool-starter/project.schema.json`） |
| セーブデータ・PlayerPrefs・ConfigFile・オートセーブ・ユーザーデータ | SaveManager / Persistence / SaveFormat |
| データ駆動・ScriptableObject・Resource・Prefab（プレハブ）・設定ファイル（JSON） | DocSpec / DocJson / DocTable / Query |
| undo・やり直し・巻き戻し（rewind） | Worldline |

## モジュール 1 行紹介

- **Persistence** — 値をディスクに保存し、また読み戻すための汎用のしくみ。
- **SaveManager** — セーブデータをスロット番号でファイルに保存・読み出しする薄い層。
- **SaveFormat** — セーブを「形式の名前・版・中身」で包み、版 n → n+1 の書き換えを順に通して今の形で渡す。古い版を上書きする前の控え・未来の版を上書きしない判断・見本を読むテスト（checkSamples）も持つ。
- **Worldline** — World の軌跡（履歴・巻き戻し・リプレイ・分岐の土台）。時間区間の振り付けは Timeline（別物）。
- **JsonCodec** — 値 ⇄ JSON の純変換ヘルパ（expect 系 / encode・decode）（engine/src/core にある）。
- **DocJson** — Doc を読むときの JSON 道具箱。parse・デコード補助（atNode 等）と fail-open 読み込み（loadOr・checkVersion）。
- **DocSpec** — Doc 1 種の欄の宣言（DocField の並び）から、読む・schema・出した Doc と schema の照らし（checkFiles）を作る。形違い・範囲外・知らない鍵は欄ごとに既定値のまま 1 行言う。
- **DocField** — Doc の欄 1 つの宣言（JSON の鍵・形・範囲・見出し）。JSON の形は型ごとに 1 つ（vec2 は {x, y} で書き [x, y] も読む・色は hex と rgb を分ける）。
- **`bin/fge doc new <名前> key:型=default[min,max]@label …`** — 新しい Doc の .flix（`src/doc/<Name>Doc.flix`）と Res への 3 行（型の欄・defaults・`Res.docRows` の 1 行）を 1 回だけ書く。型は text・textList・int・float・bool・hex・rgb・vec2（choice・record・group は手書き）。既存のファイルは上書きせず、Res の 3 か所が読めなければ何も書かずに足す 3 行を出して止まる。JSON と schema は書かない（`bin/fge task doc-schema`）。
- **EcsCodec** — 「番号ごとの値の表」を JSON と相互変換する共通ヘルパ。
- **CatalogContainer** — 「1 ファイル = 1 種類の一覧」を表す汎用の入れ物。
- **Schema** — リソース（ゲームデータ JSON）の形を宣言する公式スキーマ方言（例: level.json の隣の level.schema.json）。データの形（type / required / default）はゲームも検証に使い、見せ方（widget）はエディタ専用でエンジンは開けない封筒として運ぶ。未知の type タグ・kind は黙って通さず Err にする。
- **Resources** — 描く元（Doc・アトラス・シェーダー）と World の組。Bevy の Resource にならい、読むだけの物を World の外に置く。系・絵・読む口は `system` / `view` / `read` が組を渡し、描く元を替えるのは読み直しの行（`reloadRow`）だけ。
- **DocTable** — Doc の一覧表（id・パス・読み直し）1 枚から、watchFile の配線・一括リロード・ActiveDocs の名乗りを導出する。一覧の手写しを 1 か所に。既定は `row` で 1 行、外れる行に `watchOnly` / `reloadAllOnly` / `activeWhen` を被せる。

## 新しい Doc（*.kind.json）を 1 つ足す順

1. **Schema** — 形を宣言する（`*.schema.json`。任意）
2. **`<X>Doc.flix`** — 型と fromJson/toJson を書く（decode は JsonCodec、エラー位置は DocJson.atNode）
3. **DocJson** — decodeObject で fromJson を 1 行に / loadOr で fail-open 読み
4. **DocTable** — 一覧表に 1 行足す（watch・F1 リロード・表示中バッジが導出される）
5. **Persistence / EcsCodec** — セーブに乗る値だけ（表なら EcsCodec）
