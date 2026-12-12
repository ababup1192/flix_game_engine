# イベント付き 2D RPG 向け 統合ライブエディタ設計・実装計画（v3.2）

作成日: 2026-12-11  
改訂履歴: v3.2（[unified-live-editor-rpg-plan.review-v3.1.md](file:///Users/abab/Desktop/flix_game_engine/plans/unified-live-editor-rpg-plan.review-v3.1.md) の 3 点＋実装メモ 5 点を反映・Slice 1 実装着手）  
対象リポジトリ:
- `flix_game_engine`（Flix エンジン本体・`engine_web/js/fge-telemetry.js`・`plugins/novel-stage`・Pure-Go `bin/fge live`）
- `flix-game-live-editor`（**統合ライブエディタ UI の主リポジトリ**、`v0.2.0` として `dist.tar.gz` 配信）
- `flix-novel-editor`（既存 Web Components `<yarn-editor>` / `<flow-graph>` の提供元、および `--kind novel` 旧互換 `v0.1.0` 維持）

---

## 1. 背景とゴール

### 1.1 解決したい課題
現在、`flix_game_engine` はゲーム調整用の `flix-game-live-editor` と台本編集用の `flix-novel-editor` の 2 系統を別々に起動する構成になっている。**「イベント付き 2D RPG」** や **「ミニゲーム付きノベル」** のように、**動く画面（60fps・物理・複数 Doc・オブジェクト）** と **会話イベント（Yarn・変数・演出・選択肢）** が 1 本のゲーム内で混ざり合う作品では、以下の課題が生じる。

1. **体験の分断**: 探索・戦闘の Doc 調整と、NPC 会話・イベント台本の確認を 1 画面で行き来できない。
2. **同時進行（混ざり合い）の不可視性**: 移動・戦闘中に流れる掛け合い（`Overlay` バンター）と、攻撃・移動イベントの時間軸上の重なりが見えない。
3. **複数プラグイン共存時の衝突**: `statusLine`・ライブイベント・`App.onRequest` のルート衝突や上書き事故が起きやすい。
4. **汎用 Doc 編集の不足**: 2D RPG では複数 Doc（`editor.resources` の glob パターン展開）と、`DocSpec.writeSchemas` が出力する `kind: "field"` 形（`group`/`order` 付き）および `Schema.flix` の手書き `list`/`record`/`catalog` 形の両形式を扱う必要がある。

### 1.2 ゴール（目指す体験）
**「1 つの起動（`bin/fge live`）・1 つの統合 UI シェル・文脈連動＋Focus mode」** を実現する。

- **純アクション／純パズル**: 従来どおりゲーム編集（Doc・タイムライン・オブジェクト選択）のみをシンプルに表示。
- **純ノベル**: 起動時から **Focus mode**（タイムライン折りたたみ・右ペイン拡大・`<yarn-editor>`＋`<flow-graph>`＋変数パネル）で開き、従来のノベル用エディタと同等の執筆体験を維持。
- **イベント付き 2D RPG（ハイブリッド）**:
  - **探索・戦闘（`novel=none`）**: 右ペインは `Doc`、下ペインは `Timeline`。
  - **動きながらの掛け合い（`novel=overlay`）**: 右ペインは `Doc` を維持し、上部に **1 行ミニ台詞帯**（`Open in script` ボタン付き）を表示。下タイムラインに **`💬 Dialogue` トラック** が並び、攻撃・移動と台詞の重なりを一望できる。
  - **本格会話（`novel=modal`）**: 操作ロックを伴う NPC イベントに入ると、右ペインが自動で **`Script`** へ切り替わり現在行を追従。1 クリックで **Focus mode** へ展開できる。
  - **画面クリック AI メモ**: キャラ・敵・HUD をクリックすれば `object` メモ、会話枠をクリックすれば現在行付きの `yarn` メモ、何もない背景クリックは画面全体の `stage` メモとして同じ `debug/ai-memos/inbox.json` v2 へ保存される。

> **スコープ外（別計画へ分離）**: `Replay.flix` の 120f キーフレームスナップショット（`docGen` 設計含む）は、今回の 2D RPG 検証（§6.2）が `App` 標準 `/scrub`（不変 `World` 履歴 O(1)）で完結するため本計画から外し、別計画として扱う。

---

## 2. 全体アーキテクチャ

```mermaid
flowchart TB
  subgraph Game["Layer 1: ゲーム + Flix エンジン (WASM / Desktop)"]
    World["World (RPG探索/戦闘 + NovelStage.Stage + RpgExt)"]
    Driver["NovelStage.Driver[RpgExt]<br/>(withCommand / withCommandAfter / withOnLine / withExtSnapshot)"]
    Status["App.addStatusField (ef多相・1-case enum)<br/>(key=value 空白区切り: novel / line / vars)"]
    Events["App.addLiveEvents (追記型・リング256件)<br/>(Audio / Dialogue / Gameplay / Custom)"]
    Layers["Annotate.Hit (無変更) + App.withDialogueLayers<br/>(objectsJson内でzIndex×層表からrole導出)"]
    History["App 標準履歴スクラブ (/scrub?back=N, O(1))"]
    RD["App.RemoteDebug + LiveDebug.isReadOnlyGetRoute<br/>(GETは許可4経路のみ・他GETはHTTP 405 / WASM error:405)"]
    WebJS["engine_web/js/fge-telemetry.js<br/>(ev.source===window.parent + ev.origin検証)"]
    World --> Driver
    World --> Status
    World --> Events
    World --> Layers
    World --> History
    Status --> RD
    Events --> RD
    Layers --> RD
    History --> RD
    RD <--> WebJS
  end

  subgraph Go["Layer 2: Pure-Go 統合サーバ (bin/fge live)"]
    Guard["withLocalGuard (Host / Origin / Sec-Fetch-Site / 8MB)"]
    Reg["liveModule Registry (core / doc / yarn / ai-memos)"]
    Cap["GET /api/config (+ /api/meta 互換)"]
    DocMod["Doc Module (/api/docs glob展開 + /api/doc?path= + /api/schema?path= + SHA-256 ETag 409)"]
    YarnMod["Yarn Module (PUT /api/yarn Mutex+15s + buildGen)"]
    MemoMod["AI Memo Module (inbox.json v2 atomic write + /item パッチ)"]
    Guard --> Reg
    Reg --> Cap
    Reg --> DocMod
    Reg --> YarnMod
    Reg --> MemoMod
  end

  subgraph UI["Layer 3: 統合ライブエディタ UI (flix-game-live-editor v0.2.0)"]
    Client["共通 RemoteDebugClient<br/>(ev.source===iframe.contentWindow + ev.origin厳格検証 + in-flight制御)"]
    Left["左: 単一ゲームiframe (ホバーroleでobject/yarn/stage自動判別)"]
    Right["右: 文脈連動インスペクタ<br/>(field/2階層両対応Schemaフォーム / TS直ホスト <yarn-editor> & <flow-graph> / 共通AIメモ)"]
    Bottom["下: マルチトラックタイムライン<br/>(playhead独立更新 + 入力 / イベント / 💬Dialogue区間 / AIメモ)"]
    Client <--> Left
    Client --> Right
    Client --> Bottom
  end

  WebJS <-->|postMessage (same-origin)| Client
  RD <-->|HTTP (Desktop)| Client
  Go <-->|HTTP /api/*| UI
```

---

## 3. Layer 1: エンジン＆プラグイン＆Web JS 設計

Flix の設計原則（不透明 ADT・1-case enum による型展開抑制・完全純粋・エフェクト多相維持・`max-lines` 1200 行上限・JVM 64KB メソッド上限回避）を厳守する。

### 3.1 `Annotate.Hit` 無変更＋`objectsJson` での `role` 導出
`Annotate.Hit` は公開レコードエイリアス（生成箇所 13 箇所）であり、`Hit.kind` は描画プリミティブ種別（`"sprite" | "text" | "box" | ...`）として `continuesText` や背景除外で使われている。

- **`Annotate.Hit` レコード自体は 1 フィールドも変更しない**。
- **`Annotate.HitRole` enum は 3 値**（`Entity | Hud | Dialogue`）とする：
  - `Annotate.Context` レコードも変更せず、**`App.withDialogueLayers(layers: List[t], app)`** で対話枠の層を非破壊に追加登録する。
  - `App.Internal.LiveDebug.objectsJson` へ層の z 範囲テーブル（`Annotate.toTable` の結果）を渡す配線を追加し、各 `Hit` の `zIndex` から `role`（`"entity"` / `"hud"` / `"dialogue"`）を動的導出して `JsonCodec` で出力する。
  - 背景（`shader` と全面 `box`）は従来どおり `objectsJson` から除外し、**どのオブジェクトにも当たらない空白クリック時**を UI 側で `stage`（画面全体）メモとして扱う。

### 3.2 `App` の構造化ステータス＆追記型ライブイベント

1. **`App.addStatusField`（エフェクト多相 `ef`・1-case enum ラップ・既存互換形式）**
   ```flix
   // App.Internal.RecFields（生 Map を露出させず 1-case enum で包む）
   enum StatusFieldsData[w: Type, ef: Eff] {
       case StatusFields(List[(String, w -> String \ ef)])
   }
   pub type alias StatusFields[w: Type, ef: Eff] = StatusFieldsData[w, ef]

   // App.flix
   pub def addStatusField(key: String, f: w -> String \ ef, app: App[w, ef]): App[w, ef]
   ```
   - **出力形式**: 各エントリを `key=value`（値が空の欄は省略、ただし予約キー `"_legacy"` は値そのまま、`novel` は Closed 時も必ず `novel=none` を出力）で空白区切り連結する（例：`novel=modal line=01_forest.yarn:21 vars=$trust:3`）。これにより既存の `novel-editor` パーサと 100% 互換を保つ。
   - 同一 `key` の重複登録時は `Log.warnThen` で 1 行警告して後勝ち更新する。
   - 既存の `withStatusLine` は予約キー `"_legacy"` のみを差し替える実装とし、`attachLive` の**後**に `withStatusLine` を呼んでも `novel` / `line` / `vars` が消えないようにする（`appendStatusLine` も互換維持）。

2. **`App.addLiveEvents`（追記型・拡張可能カテゴリ・増分取得＋リング上限）**
   ```flix
   pub enum LiveEventCategory with Eq, ToString {
       case Audio
       case Dialogue
       case Gameplay
       case Custom(String)   // 任意プラグイン向け拡張カテゴリ
   }
   pub type alias LiveEvent = { category = LiveEventCategory, id = String, label = String }

   pub def addLiveEvents(f: { before = w, after = w } -> List[LiveEvent] \ ef, app: App[w, ef]): App[w, ef]
   ```
   - 追記型とし、`App.withAudio`・RPG 本体の戦闘イベント・`NovelStage` の台詞イベントが共存できる。
   - `Annotate.State` に保持するイベント列は **直近 256 件のリングバッファ** とする。`/flow`（最大 36000 フレーム）実行中はライブイベントを積まず、`/scrub` で過去フレームを閲覧している間もイベント履歴自体は巻き戻さない（直近 256 件をそのまま参照）。
   - **詳細イベント取得と増分同期**:
     - 既存の `GET /state` の `events=` には互換のため英数・`_`・`-` のみの id を使った `frame:category:id` を出力する（例：`120:Dialogue:dialogue_line`, `180:Dialogue:dialogue_closed`）。コロンを含む `file:line` や日本語ラベルはテキスト行には載せない。
     - 日本語ラベル・`file`・`line` を含む JSON 応答は **`GET /state?view=events&since=<frame>`**（`{"truncated": bool, "events": [...]}` 形式、`since` より新しいイベントのみ返す増分取得、`JsonCodec` 生成）で返す。`App.RemoteDebug.View` へ `case Events` を足す際は、`engine_world` 内の網羅 `match` 箇所をすべて同時更新する。
     - 会話終了イベントは `LiveEventCategory.Dialogue` の予約 id `"dialogue_closed"` とし、UI 側で `Dialogue` イベント開始〜次の `Dialogue` または `"dialogue_closed"` までをタイムラインの区間バーへ集約する。

### 3.3 `RemoteDebug` と `engine_web/js/fge-telemetry.js`（4 層目セキュリティ＆1200 行上限対策）
現状整理：`App.RemoteDebug.remoteDoc` の空 body クエリ転送と `/halt`・`/scrub` の POST 限定は既に実装済みであり、不足しているのは以下の 4 点：

1. **`RemoteDebug.flix` の余白確保（Phase 0a 先頭タスク）**: 現在ちょうど 1200 行のため、まず既存のルーティング補助関数を `App.Internal.LiveDebug` へ約 100 行切り出して余白を作る。
2. **共通メソッド判定表（ホワイトリスト方式・HTTP ＆ WASM 両対応）**:
   - 止める表ではなく **GET で通す読み取り専用経路の表 `App.Internal.LiveDebug.isReadOnlyGetRoute(path: String): Bool`**（`/help`, `/state`, `/starts`, `/shots` の 4 経路のみ `true`）を純粋関数として 1 箇所に定義する（将来追加されるプラグイン独自ルートや `/flow`・`/duck` の漏れを構造的に防ぐ）。
   - Desktop HTTP（`RemoteDebug.open`）では、`GET /render`（HTTP スレッドで先行処理する既存経路）を除き、`GET` で `not isReadOnlyGetRoute(path)` なら **HTTP `405 Method Not Allowed`** を返す。
   - WASM 経路（`handleRemote`）でも `GET` で `not isReadOnlyGetRoute(path)` なら **`error: 405 Method Not Allowed`** を返し、`handleRemoteGet` の `case _ => handleRemoteFallback` を廃止してカスタムルート（`/vars`・`/dialogue`）の GET 通過を塞ぐ（405 判定は `handleRemote` 内に置き、`pollPage` で先行処理される `GET /diag` を壊さない）。
   - `remoteDoc` のレガシー空 body クエリ経路と `App.onRequest` 重複登録には `Log.warnThen` を追加する。
3. **Web（WASM）受け口の 4 層目セキュリティ（`engine_web/js/fge-telemetry.js`）**:
   - `window.addEventListener("message", ev => ...)` の先頭で **`ev.source === window.parent` かつ `ev.origin === window.location.origin`** を必須検証し、不一致メッセージは無視する。
   - 返信も `window.parent.postMessage(reply, "*")` を廃止し、**`window.parent.postMessage(reply, ev.origin)`** とする。
   - ゲーム iframe は別 document（Document PiP）へ移さず同一 document 内の CSS フローティングポップアップ（リロード無し）を維持するため、WASM の World・履歴・スクラブ状態および `window.parent` 検証が一切途切れない。

### 3.4 `NovelStage` のハイブリッド拡張（`Presentation`・背景保持・割込・イベント配線）
1. **`Presentation` enum と `ActiveRec` / `RunBox` 配線**:
   ```flix
   pub enum Presentation with Eq, ToString {
       case Modal    // 操作ロックを伴う本格会話（NPC イベント・選択肢）
       case Overlay  // 移動・戦闘と並列に流れる掛け合い（無線・バンター）
   }
   ```
   - `ActiveRec[c]` と内部 `RunBox[c, ext]` に `presentation: Presentation` と **`overlayTimer: Float64`**（ユーザーの `AutoSkip` 設定とは完全独立の自動送りタイマー）を追加し、`toBox` / `fromBox` で相互変換する。
   - `openAs(drv, presentation, node, now, st, ext)` を追加（既存 `open` / `openAt` は `Modal` 既定で互換）。
   - **Overlay 規約**:
     - `Overlay` 中は `overlayTimer` で自動進行し、決定キー（Enter/Space）はゲーム側のアクションを優先させる。
     - **`<<hold>>`（`Wants.WaitOrTap(sec)`）**: `Overlay` では `Wants.Wait(sec)` として扱い、指定秒数待ってから自動で次へ進む（警告不要）。
     - **選択肢（`options`）**: `Overlay` で選択肢に到達した場合は `Log.warnThen` で警告して会話を閉じる（`StageData.Closed` へ遷移）。勝手な自動選択で `$変数` や分岐が壊れるのを防ぐ。
     - **割込とロールバック**: `Overlay` 再生中に `Modal` を開始した場合、まず `Modal` を `open` して最初の台詞を積んだ**後**に `Backlog.restart` を呼ぶ（1 行目が Modal の最初の台詞になり、Modal 1 行目の `rollback` で `Banter` へ戻らない）。なお仕様として、この割込時に Banter までの履歴表示（`rows`）はリセットされ、既読（`read`）と Overlay 中に実行済みコマンド（`give_item` 等）の `ext` 効果は保持される。`Modal` 中の `Overlay` 呼び出しは無視して `Modal` を保護する。
2. **`Closed` 時の背景保持（`keepBackdropOnClose` 完全配線）**:
   - `StageData.Closed(YarnStorage.Storage, Plugin.Backlog.State, Option[Plugin.Backdrop.State[c]])` へ拡張。
   - `ConfigRec` に `keepBackdropOnClose: Bool`（既定 `false`）を追加し、`fromBox`（`true` なら `Some(box#backdrop)` を残す）、`toBox`（`Some(bg)` をそのまま引き継ぐ）、`toJsonWith` / `fromJson` の `closed` ブランチ（`"backdrop"` 欄の保存・復元）まで一貫対応する。
   - `Closed` 時の背景描画用に `closedBackdropView(now, cfg, st): Option[{ view = Backdrop.View, frame = Backdrop.Frame }]` を追加（既存 `viewModel: Option[FrameView]` は `Closed` で `None` のまま互換維持）。
3. **ライブイベント＆ステータス配線**:
   - `dialogueEventsOf(access: LiveAccess[w, c, ext]): { before = w, after = w } -> List[App.LiveEvent]` を追加し、`before` → `after` の現在行変化を `Dialogue` イベント、終了を `"dialogue:closed"` として純粋生成する。
   - `attachLive` 内で `App.addStatusField`（`novel`・`line`・`vars`）および `App.addLiveEvents(dialogueEventsOf(access))` を自動接続する。

---

## 4. Layer 2: Pure-Go 統合サーバ設計（`bin/fge live`）

### 4.1 ファイル分割と全ルート対応表（レビュー指摘 3 解消）
`go/cmd_live.go` と `go/cmd_live_novel.go` を以下の責務へ整理し、`liveModule` 登録表で 1 サーバへ統合する：
- `go/live_registry.go`（起動中サーバ登録簿：`flock`＋`startedAt`/`exe` 照合）
- `go/live_bundle.go`（`dist.tar.gz` 一時展開→`Rename`＋`version.json` 照合）
- `go/live_memos.go`（`memoModule`：原子的書き込み＋`/item` 単位パッチ）
- `go/live_server.go`（共通土台 `withLocalGuard`＋`liveModule` 登録表）
- `go/live_mod_doc.go`（`docModule`） / `go/live_mod_yarn.go`（`yarnModule`）

**全 HTTP ルート対応表（既存 game / novel の全 18 ルートを漏れなく収容）**:

| 担当モジュール | ルート | 役割・後方互換 |
|---|---|---|
| **共通土台** (`live_server.go`) | `GET /`, `GET /game/*` | 統合エディタ静的配信・WASM ゲーム配信 |
| **共通土台** (`live_server.go`) | `GET /api/config` | 統合設定（既存 novel 互換 `gameUrl`, `yarnFiles`, `aspect` ＋ `capabilities`, `defaultLayout`, `buildGen`） |
| **共通土台** (`live_server.go`) | `GET /api/meta` | 既存 game-live-editor 互換（`title`, `designWidth`, `designHeight`, `resources`, `live`）を維持 |
| **`docModule`** (`live_mod_doc.go`) | `GET /api/docs` | `project.json` の `editor.resources` の **`pattern`（glob）を展開** した編集可能 Doc 一覧 |
| **`docModule`** (`live_mod_doc.go`) | `GET/POST /api/doc[?path=]` | Doc 読み書き（`path` 省略時は主 Doc）。SHA-256 ETag＋`If-Match` 不一致時 `409 Conflict` |
| **`docModule`** (`live_mod_doc.go`) | `GET /api/schema[?path=]` | 対象 Doc の `editor.resources` に紐づく schema.json を返却（`path` 省略時は主 Doc の schema） |
| **`docModule`** (`live_mod_doc.go`) | `GET/POST /api/flows` | フロー一覧・保存（`id` 正規表現検査・原子的書き込み） |
| **`yarnModule`** (`live_mod_yarn.go`) | `GET/PUT /api/yarn?path=` | `.yarn` 読み書き（`PUT` は `sync.Mutex`＋`exec.CommandContext(15s)` 同期ビルド＋`buildGen` 返却） |
| **`yarnModule`** (`live_mod_yarn.go`) | `POST /api/play`, `GET /api/graph`, `GET /api/vocab`, `GET /api/game-file` | ノベル実行ジャンプ・ノードグラフ（mtime キャッシュ）・語彙・アセット配信 |
| **`yarnModule`** (`live_mod_yarn.go`) | `GET /api/vars` | 宣言済み変数一覧（`listNovelDeclaredVars`）を返却（変数パネルで使用） |
| **`yarnModule`** (`live_mod_yarn.go`) | `POST /api/vars`, `POST /api/duck` | `--kind novel`（Elm 版）互換のため現状どおり `200 {"ok":true}` を維持（WASM 直通が主経路） |
| **`memoModule`** (`live_memos.go`) | `GET/POST /api/ai-memos`, `POST/DELETE /api/ai-memos/item`, `GET /api/ai-memo-counts` | 統合 `inbox.json` v2（原子的書き込み・`id` 単位パッチ・全ゲーム共通のメモ件数取得） |

### 4.2 glob パス検証・原子的書き込み・複数タブ同期
- **glob 展開と許可検証**: `/api/doc?path=` および `/api/schema?path=` は `filepath.EvalSymlinks` で実パスを解決し、`project.json` の `editor.resources` のいずれかの `pattern`（`filepath.Match` / glob 展開結果）に一致するファイルのみ許可する。`PUT /api/yarn` も `listNovelYarnFiles(gameDir)` との一致＋`EvalSymlinks` を必須とする。
- **原子的書き込み**: すべての書き込み API は同ディレクトリ `os.CreateTemp` → `Sync` → `Close` → `os.Rename`。
- **複数タブ `buildGen` 同期**: デバウンス（150ms）はクライアント側で行い、サーバ側 `PUT /api/yarn` はビルド成功ごとに `buildGen` をインクリメントしてレスポンスと `X-Fge-Build-Gen` ヘッダに載せる。各タブは自身の `lastBuildGen` と比較して再読込する。

---

## 5. Layer 3: 統合ライブエディタ UI 設計

### 5.1 技術スタック統合（案 A: TS 統合シェル＋既存 Web Components 直接ホスト）
- **主リポジトリ**: `flix-game-live-editor`（`v0.2.0`）。
- **台本・グラフ**: `flix-novel-editor` の `<yarn-editor>` と `<flow-graph>`（独立した TypeScript Web Components）を Elm ランタイム・XHR モンキーパッチなしで統合シェルへ直接マウントする（CSS 変数 `--script-icon-*` 等のスコープ隔離を実施）。
- **旧互換**: `flix-novel-editor`（Elm 版 `v0.1.0`）は `bin/fge live --kind novel` のフォールバックとして 1 リリース期間維持。
- **UI デザイン実装の進め方**: 統合 UI のデザイン・スタイル実装は Codex 等へ委譲し、こちらで契約適合・結合テスト・ブラウザ実機検証を担う分担とする。

### 5.2 文脈連動レイアウトとラベル方針
独自造語を避け、アイコンと一般的な英語／簡潔ラベル（`Auto-follow`・`Focus mode`・`Open in script`・`Doc`・`Script`・`AI Memos`）を用いる。

| 画面状態 | 左ペイン（単一ゲーム iframe） | 右ペイン（インスペクタ） | 下ペイン（タイムライン） |
|---|---|---|---|
| **探索・戦闘（`novel=none`）** | オブジェクト選択可（`role` で判別） | **`Doc`**（Doc 切替セレクタ付き） | 表示（Input / Event / AI Memos） |
| **動きながらの掛け合い（`novel=overlay`）** | `entity`/`hud`→`object`、`dialogue`→`yarn`、余白→`stage` | **`Doc`** 維持 ＋ 上部に **1 行ミニ台詞帯**（`Open in script` 付き） | 表示（Input / Event / **`💬 Dialogue`** / AI Memos） |
| **本格会話（`novel=modal`）** | 会話枠クリックで `yarn` メモ | **`Script`**（`<yarn-editor>`）へ自動切替（`Auto-follow ON` 時） | 表示（1 クリックで折りたたみ可） |
| **Focus mode（純ノベル起動時 / トグル）** | 左 35〜40% に縮小 | **`Script` フル画面**（`<yarn-editor>` / `<flow-graph>`・変数パネル・書き出し） | 自動折りたたみ |

### 5.3 実コード準拠の汎用 Schema 自動フォーム（レビュー指摘 1 解消）
`templates/*/assets/*.schema.json` の実データに完全準拠し、Breakout 専用コード（`isBreakoutSchema`・`GROUP_LABELS`）を全廃する：

1. **2 つの構造を両方サポート**:
   - **フラット `field` 形**（`DocSpec.writeSchemas` 出力、全 264 件の主流）：`kind === "field"` のエントリを `group` でまとめ、`order` 昇順に並べて描画する。
   - **2 階層セクション形**（`list`・`record`・`catalog`）：折りたたみカード＋要素追加／削除として描画する。
2. **全 `type`（文字列・オブジェクト両方）と `widget` 優先判定**:
   - **① `widget` を最優先で判定**: `widget: "color"` → カラーピッカー＋HEX 入力、`widget: "key"`（`DocField.keyList`）→ キー割当 UI。
   - **② `type` がオブジェクトの場合**: `{"enum": [...]}`（`DocField.choice`）→ セレクトボックス、`{"list": "text"}`（`DocField.textList`）→ 文字列リスト入力、`{"list": "float"}` → 数の並び入力。
   - **③ `type` が文字列の場合**: `float` / `int` / `number`（`step` 指定優先、未指定時は範囲から自動算出）、`bool`（JSON boolean トグル）、`text` / `string`（テキスト入力）、`vec2`（`X`/`Y` 2 数値ペア）、`color`（カラーピッカー）、`record`（field 内 1 段入れ子カード）、`grid` / `json` / `object`（深いネストは「Edit JSON」ドロワーへフォールバック）。
   - **④ `role: "material"`（`sprite.schema.json` 等の JSON Schema 方言）**: 汎用フォーム対象外とし、「Edit JSON」または専用エディタへ回す。
3. **競合検出と WASM 反映順**: 編集保存時はまず `POST /api/doc` を送り、`200` の時だけゲーム側へ `POST /doc`（メモリ上書き）を送る。`409 Conflict` の時はゲームへ送らず「外部で更新されました：[Reload] / [Overwrite]」バナーを表示する。

### 5.4 共通 `RemoteDebugClient`（4 層セキュリティ＋リロード無しポップアップ＋性能）
- ゲーム iframe は同一 document 内の **CSS フローティングポップアップ（リロード無し）** で拡大表示し、別 document（Document PiP）へ移さない（WASM 再起動による World・履歴消失を防止）。Document PiP を使う場合もエディタ側パネル（ミニ台詞帯・タイムライン）のみに限定する。
- エディタ側は `ev.source === iframe.contentWindow` と `ev.origin === window.location.origin` を厳格検証し、ゲーム側 `fge-telemetry.js` も `ev.source === window.parent`・`ev.origin` 検証＋origin 指定返信を行う。
- `GET /state?view=events&since=<frame>` で増分取得し、走行中は `playhead`（`style.left`）のみ更新して DOM 再構築を抑止する。

---

## 6. 検証用リファレンス実装：イベント付き 2D RPG（`forest_quest`）

### 6.1 構成
- **複数 Doc（`DocSpec` 生成＋`Schema.flix` 手書きの 2 形式を網羅）**:
  - `assets/rpg.game.json` + `DocSpec.writeSchemas` 生成の `assets/rpg.schema.json`（`field` 形 `group`/`order`：`heroSpeed: float`, `spawnPos: vec2`, `showHitboxes: bool`, `accentTint: color`, `difficulty: choice`, `camera: record`）
  - `assets/enemies.doc.json` + `Schema.flix` の手書き `catalog` 形 `assets/enemies.schema.json`（`project.json` の `editor.resources` に `pattern: "assets/*.doc.json"` で登録し、glob 展開＋複数 Doc 切替＋2 階層 `catalog` フォームを同時検証）
- **Yarn 台本**:
  - `assets/talk/01_forest.yarn`: `Banter`（`Presentation.Overlay`：移動中に自動送り掛け合い）と `OwlEvent`（`Presentation.Modal`：選択肢＋`<<give_item potion 1>>`＋`<<audio se se_ok>>`＋`$trust` 更新）。
- **Flix 連携**:
  - `RpgExt = { potions = Int32, bgm = String }` を `NovelStage.Driver[RpgExt]`（`withCommand`・`withExtSnapshot`・`LiveAccess`）へ接続。
  - `App.withDialogueLayers(Layer.Dialogue :: Nil)`・`NovelStage.attachLive`（`addStatusField`＋`addLiveEvents` 自動接続）を `Game.flix` へ配線。

### 6.2 クリーンルーム E2E 検証シナリオ（6 項目）
1. **縦切り最小検証（探索 → `Overlay` 掛け合い）**: 移動中に `Banter` が始まると、決定キーでアクションできるまま右ペインは `Doc` 維持＋上部ミニ台詞帯＋下タイムラインに `💬 Dialogue` 区間バーが出ること。
2. **複数 Doc・全型 Schema・409 検出**: `field` 形（`vec2`/`bool`/`color`/`choice`/`record`）と `catalog` 形（敵の追加・削除）の編集、別 Doc（`enemies`）への切替、外部ファイル変更後の `409` バナー表示が動作すること。
3. **`Overlay` → `Modal` 割込＆自動切替**: 掛け合い中にフクロウへ話しかけると `Banter` が中断して `Modal` 開始後に `Backlog.restart` が走り、`Modal` 1 行目からの `rollback` で `Banter` へ戻らず、右ペインが自動で `Script` へ切り替わり追従すること。
4. **Focus mode**: Focus mode でタイムラインが畳まれ、`<yarn-editor>`・`<flow-graph>`・変数パネル・`PUT /api/yarn` 即時反映・2 タブ間 `buildGen` 同期が動作すること。
5. **画面クリック AI メモ自動判別**: 主人公→`object`、会話枠→`yarn`（現在 `file:line` 付き）、余白→`stage` が `/api/ai-memos/item` 経由で同じ `inbox.json` v2 へ原子的保存されること。
6. **スクラブ＆ロールバック＆フローティングポップアップ**: `App` 標準 `/scrub` で掛け合いフレームへ O(1) 巻き戻しでき、`rollback` で `RpgExt#potions` が二重加算されず、CSS フローティングポップアップ切替後もリロード無しで通信・状態が維持されること。

---

## 7. 縦切り優先の実装フェーズ

大きな手戻りを防ぐため、まず **Slice 1（Phase 0a → 1 → 2）で「`Overlay` の台詞トラックが下タイムラインに出る縦の 1 本」を通し、6.2 のシナリオ 1 を実機検証** してから残りへ進む。

| Phase | 対象リポ | 主な作業内容 | 完了ゲート |
|---|---|---|---|
| **Slice 1: Phase 0a** | `flix_game_engine`（Flix Core + Web JS） | `RemoteDebug.flix` から約 100 行を `LiveDebug` へ切り出し余白確保、`LiveDebug.isReadOnlyGetRoute`（HTTP 405 + WASM `error:405` + GET カスタム遮断）、`fge-telemetry.js` の `ev.source`/`ev.origin` 検証、`App.addStatusField`（`ef` 多相・1-case enum・`_legacy` 互換）、`App.addLiveEvents`（リング 256 件・`?view=events&since=`）、`App.withDialogueLayers`＋`objectsJson` での `role` 導出 | `make test-engine_world` 全緑、JVM 64KB・`max-lines`・`layers` パス |
| **Slice 1: Phase 0b** | `flix_game_engine`（`novel-stage`） | `Presentation`（Modal/Overlay・独立 `overlayTimer`・Modal 開始後 `Backlog.restart`・Overlay `<<hold>>`→`Wait`・選択肢警告クローズ）、`dialogueEventsOf`＋`attachLive` 自動接続 | `bin/fge plugin check` OK、`TestPluginNovelStage` 全緑 |
| **Slice 1: Phase 1** | `flix_game_engine`（Go） | `cmd_live.go` 4 分割、`liveModule` 登録表（全 18 ルート対応表どおり実装）、互換 `/api/config`＋`/api/meta`、glob 展開 `/api/docs`・`/api/doc?path=`・`/api/schema?path=`＋SHA-256 ETag 409、原子的書き込み、`/api/ai-memos/item`・`/api/ai-memo-counts`、`PUT /api/yarn` Mutex＋15s＋`buildGen` | `go test ./...`（パストラバーサル・glob 外拒否・CSRF・409・2 タブ `buildGen` 含む）全緑、`make go-build` |
| **Slice 1: Phase 2** | `flix-game-live-editor`（統合シェル＋最小検証） | 共通 `RemoteDebugClient`（`ev.source`/`ev.origin` 厳格検証）、統合シェル（左単一 iframe＋CSS フローティングポップアップ・文脈連動右ペイン・ミニ台詞帯・下タイムライン `💬 Dialogue` 区間トラック・`role` 自動 AI メモ）→ **ここで `forest_quest` 最小版で 6.2 シナリオ 1 を早期実機確認** | `tsc --noEmit && vite build` OK、シナリオ 1 の WASM ブラウザ疎通確認 |
| **Slice 2: Phase 3a** | `flix-game-live-editor` + `novel-stage`（Schema フォーム＆背景保持） | `field` 形（`group`/`order`・`choice`/`textList`/`rgb`/`record`/`vec2`/`bool`/`color`/`key`）＋`list`/`record`/`catalog` 両対応フォーム（`role: material` 除外、複数 Doc 切替、409 競合バナー、Breakout 決め打ち撤廃）、`NovelStage.keepBackdropOnClose`＋`closedBackdropView` | `tsc --noEmit && vite build` OK、全 Schema 型テスト＋シナリオ 2 確認 |
| **Slice 2: Phase 3b** | `flix-game-live-editor` + `flix-novel-editor`（Focus mode） | `<yarn-editor>`・`<flow-graph>` Web Components の直接マウント（CSS 変数隔離）、TS 変数パネル・Focus mode 切替・クライアント側 150ms デバウンス保存 | `tsc --noEmit && vite build` OK、純ノベル＆ハイブリッド台本操作確認 |
| **Slice 3: Phase 4** | クリーンルーム E2E ＋ リリース | `forest_quest` の TeaVM WASM 書き出し＆6.2 全 6 シナリオ実機確認 → `flix-game-live-editor v0.2.0`（`version.json` 付き `dist.tar.gz`）リリース → `bin/fge live` 切替（`--kind novel` 旧互換維持） | WASM ビルド＆実機 0 エラー、純ゲーム／純ノベル／2D RPG の 3 種疎通 |

---

## 8. 受け入れ基準（Definition of Done）

1. **Flix 品質・性能ゲート**: `flix_game_engine` の pre-commit 全検査（`layers`・`max-lines`・`state-shape`・`check-docs-sync`・`plugin check`）、`make test-engine_world`、`TestPluginNovelStage` がすべて緑であること。
2. **WASM（TeaVM）＆コンパイル回帰検証**: `forest_quest` の `bin/fge export-web --telemetry` が JVM 64KB エラー・TeaVM エラーなしで完了し、`make check` のコンパイル時間悪化がベースライン比 +10% 以内に収まること。
3. **後方互換**: 純アクション（`game-starter`）と純ノベル（既存サンプル＋`--kind novel`）の両方が、コード変更ゼロのまま `bin/fge live` で従来同等以上に動作すること。
4. **ハイブリッド 2D RPG 実機検証**: 6.2 の全 6 シナリオ（縦切り確認含む）がブラウザ上でコンソール／ネットワークエラーゼロで通ること。
5. **4 層セキュリティ**: Go サーバ（Host/Origin/Sec-Fetch-Site/glob＋EvalSymlinks/409）・Flix `RemoteDebug`（Loopback/Origin/ホワイトリスト GET 405 & WASM error:405/8MB）・UI `postMessage`（`ev.source === iframe.contentWindow`＋`ev.origin`）・ゲーム側 `engine_web/js/fge-telemetry.js`（`ev.source === window.parent`＋`ev.origin`＋origin 指定返信）の否定テストがすべて緑であること。
