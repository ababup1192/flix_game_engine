# Netplay サーバー側スターター & 共通プラグイン 設計・実装計画（v3.2）

作成日: 2026-12-13  
改訂履歴:
- v2: Claude v1 レビュー（58/100）の全 P0/P1 を反映
- v3: Claude v2 レビュー（74/100）の全 P0（3 件）・P1（6 件）・P2 を反映
- v3.1: Claude v3 レビュー（82/100・条件付き着工 OK）の全 P1（4 件）＋ P2 を反映し着工
- v3.2: Claude Slice 2 レビュー②（66/100）の全 P0/P1（`writerLoop` 末尾再帰分離・tick 例外安全と `/health` 連動・`acceptLoop` 耐障害・Close 応答保証・上り件数上限 `maxCommandsPerClientPerTick`・`Semaphore` permit リーク修正・`finalFrame` 補正・`FramedPacket` 共有・`serve` 名統一・テスト 7 本）を反映

方針: **GPU ゼロ・ハイブリッド構成（共通プラグイン 2 本 ＋ 最小スターター）**

---

## 1. 背景・前提とゴール

### 前提（エンジン版とローカル開発）
- `WebSocket.Client`・`LwjglNet`・`WebNet`（`79b704fc6`）および `PhysicsWorld3d.toBytes`/`fromBytes`（`6c34d8fc1`）は `main` にマージ済みだが、まだ新リリース（`v0.132.0`）にはタグ付けされていない。
- したがって本計画の実装・検証は **ローカルの `engine_full` / `engine_full_web`（`make sync-engine-full` / `make sync-engine-full-web` が `build/fpkg-store/` に作る版）** を前提として進め、`plugin.json` の `"engine"` は `""`（既存 `plugins/save/plugin.json` と同じ）とする。

### ゴール
1. 通信インフラ（RFC 6455 WS・非同期送信キュー・slow drop・フレーム刻印・異常入力破棄）を **プラグイン側へ閉じ込め**、ゲーム作者がソケットやスレッドを触らずに済むようにする。
2. ゲーム固有のロジック（`World`・コマンド・`stepFrame`・`Snapshot`）は **スターターの `shared/` に置き**、サーバー・PC クライアント・ブラウザ（Wasm）クライアントの 3 箇所で共有する。
3. サーバーは **GPU / LWJGL / ウィンドウ / 音に一切触れず**、GraalVM Native Image で単一 Linux バイナリ（~15 MB・Docker 実行可能）としてビルドできる構成にする。

---

## 2. 配置と規約（`plugins/README.md`・`bin/fge plugin check` 準拠）

| 配置 | 役割 | 中身の制約 |
|---|---|---|
| `plugins/netplay-core/` | ワイヤ型・純 Flix バイナリ読み書き・`FrameBatch`/`Snapshot` 枠・純粋 `Relay` | `plugin.json` + `src/Plugin/**` + `test/**` の `.flix` のみ（`checkLayout` 準拠）。Java 依存は `java.lang.Double` のみ（TeaVM Wasm 互換） |
| `plugins/netplay-server/` | RFC 6455 バイナリ WS サーバー・非同期送信キュー・slow drop・`/health`・20Hz ループ | `plugin.json` (`requires: ["netplay-core"]`) + `src/Plugin/**` + `test/**` の `.flix` のみ。`java.net.ServerSocket` を使うためクライアント（Wasm）へは入れない |
| `examples/netplay-starter/` | 最小の動くスターター（`examples/rig2d-demo/` と同じ流儀） | `shared/`（共有ロジック）・`server/`（サーバー専用 `flix.toml`）・`client/`（PC/Wasm 兼用 `flix.toml` + `project.json` + `web/WebMain.flix`）・`Dockerfile`（コンテキストは `examples/netplay-starter/`） |

### `plugin.json` 仕様（全欄明記）

#### `plugins/netplay-core/plugin.json`
```json
{
  "name": "netplay-core",
  "summary": "決定論ネットプレイの共通プロトコル・バイナリ Codec・純粋 Relay（セッション/seq検証・順序確定）。TeaVM Wasm 互換。Plugin.NetplayCore（写して使う）",
  "code": "copy",
  "uses": ["core"],
  "requires": [],
  "engine": "",
  "usage": "上り: Plugin.NetplayCore.encodeUplink(encodeCmd, seq, cmd) / 下り: Plugin.NetplayCore.decodeDownlink(decodeCmd, bytes) / サーバー側Relay: Plugin.NetplayCore.processFrame(frame, events, hooks, relay)"
}
```

#### `plugins/netplay-server/plugin.json`
```json
{
  "name": "netplay-server",
  "summary": "GPU ゼロの RFC 6455 バイナリ WebSocket ゲームサーバー（Virtual Threads・非同期送信キュー・slow drop・/health・20Hz ループ）。Plugin.NetplayServer（写して使う）",
  "code": "copy",
  "uses": ["core"],
  "requires": ["netplay-core"],
  "engine": "",
  "usage": "Plugin.NetplayServer.run(Plugin.NetplayServer.defaultConfig(), hooks)（テスト時は start / portOf / stop を使用）"
}
```

### ファイル・モジュール配置（`checkLayout` 厳密準拠）
- `plugins/netplay-core/src/Plugin.flix` → `pub mod Plugin { }`
- `plugins/netplay-core/src/Plugin/NetplayCore.flix` → `pub mod Plugin.NetplayCore`
- `plugins/netplay-core/src/Plugin/NetplayCore/Internal.flix` → `pub mod Plugin.NetplayCore.Internal { }`
- `plugins/netplay-core/src/Plugin/NetplayCore/Internal/Codec.flix` → `pub mod Plugin.NetplayCore.Internal.Codec`
- `plugins/netplay-core/test/TestPluginNetplayCore.flix` → `mod TestPluginNetplayCore`
- `plugins/netplay-server/src/Plugin/NetplayServer.flix` → `pub mod Plugin.NetplayServer`
- `plugins/netplay-server/src/Plugin/NetplayServer/Internal.flix` → `pub mod Plugin.NetplayServer.Internal { }`
- `plugins/netplay-server/src/Plugin/NetplayServer/Internal/WsTransport.flix` → `pub mod Plugin.NetplayServer.Internal.WsTransport`
- `plugins/netplay-server/test/TestPluginNetplayServer.flix` → `mod TestPluginNetplayServer`

※ 完了時に `plugins/README.md` の一覧にも `netplay-core` / `netplay-server` を追記する。

---

## 3. 全型定義・プロトコル・フレームの厳密な約束

### 3.1 `Plugin.NetplayCore` の公開型一覧
```flix
pub type alias ClientId = Int32
pub type alias SessionId = Int32
pub type alias ClientSeq = Int32

pub type alias Peer = {
    clientId = ClientId,
    sessionId = SessionId
}

pub type alias Envelope[cmd] = {
    clientId = ClientId,
    sessionId = SessionId,
    clientSeq = ClientSeq,
    payload = cmd
}

pub type alias FrameBatch[cmd] = {
    frame = Int32,
    commands = List[Envelope[cmd]]
}

pub type alias Snapshot = {
    targetClientId = ClientId,
    targetSessionId = SessionId,
    snapshotFrame = Int32,
    lastAcceptedSeq = ClientSeq,
    expectedHash = Int64,
    worldBytes = Vector[Int8]
}

pub enum Downlink[cmd] {
    case Snap(Snapshot)
    case Batch(FrameBatch[cmd])
}

pub enum DropReason with Eq, ToString {
    case WireMalformed
    case InvalidSession
    case StaleSeq
    case PayloadMalformed
    case NonFinite
}

pub type alias DropCounts = {
    wireMalformed = Int32,
    invalidSession = Int32,
    staleSeq = Int32,
    payloadMalformed = Int32,
    nonFinite = Int32
}

pub enum RelayEvent {
    case Connect(Peer)
    case Disconnect(Peer)
    case RawCommand(Peer, Vector[Int8])
}

pub type alias RelayHooks[cmd] = {
    decodeCmd = Vector[Int8] -> Result[DropReason, cmd],
    onConnectCmd = Option[Peer -> cmd],
    onDisconnectCmd = Option[Peer -> cmd]
}

pub type alias RelayState = {
    activeSessions = Map[SessionId, ClientId],
    lastSeq = Map[SessionId, ClientSeq],
    drops = DropCounts
}

pub type alias RelayOutput[cmd] = {
    nextState = RelayState,
    connects = List[Peer],
    disconnects = List[Peer],
    batch = FrameBatch[cmd]
}
```

### 3.2 ID 採番・なりすまし防止・`lastSeq`
- **`ClientId`・`SessionId` はどちらもサーバーが単調増加の連番（`AtomicInteger(1)`、使い回しなし）で採番**する。クエリ指定（`?clientId=`）は受け付けない。
- クライアントは初回 `Snap` の `targetClientId` / `targetSessionId` で自分の ID を知る。
- 上りパケットに `clientId` / `sessionId` は載せない。サーバーがソケットに紐づく `Peer` を権威として `Envelope` に付与する。
- **`lastSeq` は `SessionId` ごと** に管理し、新規接続時は `0` で初期化する。クライアントは `1, 2, 3, ...` と単調増加させ、番号の飛びは許容する。`clientSeq <= lastSeq`（0 以下含む）は `StaleSeq` で破棄する。
- **破棄時は `lastSeq` を進めない**（どの `DropReason` で破棄された場合も `lastSeq` は更新しない）。

### 3.3 ワイヤフォーマット（Big-Endian・先頭 1B に `protocolVersion = 1i8`）

| 向き | 関数 | バイトレイアウト |
|---|---|---|
| 上り（Client → Server） | `encodeUplink` / `decodeUplink` | `[ver:1B=1][tag:1B=3][clientSeq:4B][cmdBytes...]` |
| 下り `Snap` | `encodeSnapshotWire` / `decodeDownlink` | `[ver:1B=1][tag:1B=1][targetClientId:4B][targetSessionId:4B][snapshotFrame:4B][lastAcceptedSeq:4B][expectedHash:8B][worldLen:4B][worldBytes...]` |
| 下り `Batch` | `encodeFrameBatchWire` / `decodeDownlink` | `[ver:1B=1][tag:1B=2][frame:4B][cmdCount:4B]` + 各要素 `[clientId:4B][sessionId:4B][clientSeq:4B][cmdLen:4B][cmdBytes...]` |

- `decodeCmd` の型は上下すべて **`Vector[Int8] -> Result[DropReason, cmd]`** に統一する。
- `decodeDownlink(decodeCmd, bytes)` は `Result[String, Downlink[cmd]]` を返す。
- `Float64` は `Double.doubleToLongBits(x + 0.0)` で `-0.0` を `0.0` に正規化し、`readFiniteF64` は NaN/Infinity を `Err(DropReason.NonFinite)` として弾く。

### 3.4 1 窓内のイベント処理順と破棄優先順（`Relay.processFrame`）
Tick `t` の窓で回収した `events: List[RelayEvent]` を次の **3 フェーズ** に分けて決定論的に処理する：

1. **Connect フェーズ**: `Connect(peer)` を `clientId` 昇順で登録（`activeSessions` へ追加、`lastSeq` を `0` で初期化、`connects` に追加、`onConnectCmd` があれば `clientSeq = 0` のコマンドを生成）。
2. **Command フェーズ**: `RawCommand(peer, bytes)` を到着順に検証する。**破棄優先順（厳密）**:
   1. `WireMalformed`: ワイヤ層ヘッダ不正（`ver != 1` / `tag != 3` / 長さ 6B 未満）
   2. `InvalidSession`: `peer#sessionId` が `activeSessions` に存在しない
   3. `StaleSeq`: `clientSeq <= lastSeq(sessionId)`（0 以下含む）
   4. `PayloadMalformed` / `NonFinite`: ゲーム側 `decodeCmd(cmdBytes)` が返したエラー
   - 受理された場合のみ `lastSeq` を `clientSeq` へ更新する。受理コマンド群は `clientId` 昇順・同一 `clientId` 内は `clientSeq` 昇順で整列する。
3. **Disconnect フェーズ**: `Disconnect(peer)` を `clientId` 昇順で処理（`activeSessions`・`lastSeq` から削除、`disconnects` に追加、`onDisconnectCmd` があれば `clientSeq = 0` のコマンドを生成）。
   - ※同一窓で `Connect → Command → Disconnect` が来た場合も上記 3 フェーズ順で確定し、`Disconnect` 後の次窓に届いた古いコマンドは `InvalidSession` で破棄される。

**生成される `FrameBatch[cmd]`（`frame = t + 1`）内のコマンド並び**:
`connectCmds（clientId 昇順） ++ validCmds（clientId, clientSeq 昇順） ++ disconnectCmds（clientId 昇順）`

### 3.5 サーバー 1 Tick（`t = 1, 2, ...`）の実行順と `Snap` → `Batch` 保証
1. 前 tick `t - 1` で確定した `pendingBatch`（`frame = t`）を使って `worldT = hooks#stepFrame(t, pendingBatch#commands, world)` を計算する（`worldT` がフレーム `t` 確定状態）。
2. `WsTransport.drainEvents` で `t` の窓に届いたイベントを回収し、`Relay.processFrame(t, events, relayHooks, relay)` を実行する（出力 `out` の `out#batch` は `frame = t + 1`）。
3. **ブロードキャスト対象集合の確定**: `out#nextState#activeSessions` に載っている `SessionId` 集合のみを対象とする。イベント回収後に accept された接続はまだ `activeSessions` に居ないため、`Snap` より先に `Batch(t + 1)` が届く競合は起きない。
4. **`Snap` 投入**: `out#connects` のうち `out#nextState#activeSessions` に居る（同窓で切断されていない）新規接続へ、フレーム `t` 確定状態の `Snapshot`（`snapshotFrame = t`, `lastAcceptedSeq = 0`, `expectedHash = stateHashOf(worldT)`, `worldBytes = encodeSnapshot(worldT)`）を送信キューへ投入する。
5. **`Batch` 一斉投入**: `out#batch`（`frame = t + 1`）を **1 回だけ** `Vector[Int8]` へエンコードし、`out#nextState#activeSessions` の全接続（新規接続者も含む）の送信キューへ同じ参照を投入する。
   - 空コマンドのフレームも `Batch(frame = t + 1, commands = Nil)` を配り、フレーム進行と生存確認を兼ねる。
   - クライアント側は `batch#frame <= localWorld#frame` を無視する。
6. **tick 遅延時**: 1 ループで最大 1 tick のみ実行し、`nextTickNs = max(nextTickNs + tickNs, nowNs)` でリセットする（過負荷スパイラル防止）。

---

## 4. `Plugin.NetplayServer` API と RFC 6455 トランスポート仕様

### 4.1 公開型・関数
```flix
pub type alias ServerConfig = {
    port = Int32,
    maxConnections = Int32,
    tickHz = Int32,
    sendQueueCap = Int32,
    maxSendQueueBytes = Int32,
    maxSnapshotBytes = Int32,
    maxUplinkBytes = Int32,
    maxCommandsPerClientPerTick = Int32
}

pub type alias GameHooks[world, cmd] = {
    initialWorld = world,
    decodeCmd = Vector[Int8] -> Result[Plugin.NetplayCore.DropReason, cmd],
    encodeCmd = cmd -> Vector[Int8],
    onConnectCmd = Option[Plugin.NetplayCore.Peer -> cmd],
    onDisconnectCmd = Option[Plugin.NetplayCore.Peer -> cmd],
    stepFrame = (Int32, List[Plugin.NetplayCore.Envelope[cmd]], world) -> world,
    encodeSnapshot = world -> Vector[Int8],
    stateHashOf = world -> Int64
}

pub type alias ServerSummary = {
    port = Int32,
    finalFrame = Int32,
    finalHash = Int64,
    totalConnects = Int32,
    slowDropped = Int32,
    drops = Plugin.NetplayCore.DropCounts
}

enum Handle { case Handle(...) } // 非 pub enum で取り違えを型で止める
pub type alias ServerHandle = Handle
```
- `defaultConfig(): ServerConfig`（`port = 8080`, `maxConnections = 512`, `tickHz = 20`, `sendQueueCap = 32`, `maxSendQueueBytes = 524288` [512 KB], `maxSnapshotBytes = 4194304` [4 MB], `maxUplinkBytes = 65536` [64 KB], `maxCommandsPerClientPerTick = 8`）
- `serve(cfg: ServerConfig, hooks: GameHooks[world, cmd]): Unit \ IO`（`SIGINT/SIGTERM` シャットダウンフック付き。Flix では `run` が予約語のため `serve` とする）
- `start(cfg: ServerConfig, hooks: GameHooks[world, cmd]): ServerHandle \ IO`
- `portOf(h: ServerHandle): Int32`
- `stop(h: ServerHandle): ServerSummary \ IO`

### 4.2 RFC 6455・HTTP・slow drop の厳密仕様（`Internal/WsTransport.flix`）
- **HTTP ルーティング・タイムアウト（同一ポート）**:
  - ハンドシェイク時は `soTimeout = 5000ms`、ヘッダ最大 64 行・1 行最大 4 KB に制限し、遅いクライアントによる接続占有を防ぐ。
  - `GET /health` → HTTP `200 OK` + `application/json`: `{"ok":true,"connections":N,"frame":F,"slowDropped":D}`
  - `GET /ws`（クエリ有無不問）→ `Semaphore.tryAcquire()` が失敗なら HTTP `503 Service Unavailable` を返して即切断。成功なら RFC 6455 ハンドシェイク（101 Switching Protocols）。
  - その他のパス → HTTP `404 Not Found` を返して即切断。
- **RFC 6455 上りフレーム処理**:
  - クライアント→サーバーの **マスク必須**（`masked == false` はプロトコル違反で即切断）。
  - 分割フレーム（`FIN == 0`）は未対応として即切断。
  - `payloadLen > maxUplinkBytes`（64 KB）はメモリ保護のため即切断。
  - `opcode = 2`（Binary）: `RawCommand(peer, payload)` を `inbound` キューへ積む。
  - `opcode = 1`（Text）: 無視して読み続ける。
  - `opcode = 9`（Ping）: 同じペイロードで `opcode = 10`（Pong）を返答。
  - `opcode = 8`（Close）: RFC 6455 に従い Close フレーム（`opcode = 8`）を返答してからクローズ。
- **非同期送信キューと slow drop**:
  - 接続ごとに `ArrayBlockingQueue`（件数上限 `sendQueueCap`）と `AtomicInteger`（Batch 滞留バイト数）を持つ。
  - 初回の `Snap` は `maxSnapshotBytes`（4 MB）以下なら投入許可し、**`Snap` のバイト数は Batch 用の `maxSendQueueBytes` 予算には加算しない**（大きな Snapshot 送信中に次 tick の Batch で誤 slow drop されるのを防ぐ）。
  - 通常の `Batch` 投入時に `queueFull` または `batchQueuedBytes + msgBytes > maxSendQueueBytes` なら `slowDrop` をインクリメントし、`closeConn` を呼ぶ。
  - `closeConn` は `AtomicBoolean`（`disconnectEmitted`）の `compareAndSet(false, true)` で **通常切断・エラー・slow drop すべて同一経路で必ず 1 回だけ** `RelayEvent.Disconnect(peer)` を `inbound` へ積む。

---

## 5. スターター構成（`examples/netplay-starter/`）

- `server/flix.toml`・`client/flix.toml` は既存 `flix_game_engine` 依存とし、ローカル開発中は `examples/netplay-starter/Makefile` で `build/fpkg-store/` の最新 `engine_full` を両者の `lib/` へ同期する（`v0.132.0` リリース後は通常の GitHub 依存で動く）。
- `shared/` はローカル開発では `server/src/Shared`・`client/src/Shared` から `../../shared` への symlink とし、モジュール名は `Shared.GameProtocol`・`Shared.GameWorld` に固定する。`Dockerfile` はビルドコンテキストを `examples/netplay-starter/` とし `COPY shared/ server/src/Shared/` で直接コピーする。
- `Dockerfile` の本線は **Java 25（Virtual Threads 対応）+ Flix JAR** の堅実な実行コンテナとし、GraalVM Native Image 化は Slice 3 の追加目標（オプショナル）とする。

```text
examples/netplay-starter/
├── Dockerfile                # ビルドコンテキストは examples/netplay-starter/（shared/ を直接 COPY、symlink 問題なし）
├── shared/
│   ├── GameProtocol.flix     # MoveTo / Jump / DropBox の 3 コマンド + encode/decode
│   └── GameWorld.flix        # アバター + PhysicsWorld3d.toBytes/fromBytes の決定論 World
├── server/
│   ├── flix.toml
│   └── src/
│       ├── Main.flix         # 環境変数 PORT / MAX_CONN を読み Plugin.NetplayServer.run を呼ぶ（約25行）
│       ├── Plugin.flix       # bin/fge plugin add netplay-server で配置
│       ├── Plugin/...
│       └── Shared/...        # ローカル開発用（Dockerfile では COPY shared/ server/src/Shared/）
└── client/
    ├── flix.toml
    ├── project.json          # 720x540
    ├── src/
    │   ├── GameClient.flix   # WebSocket.Client effect のみ使用（PC・Wasm 完全共通）
    │   ├── Main.flix         # PC版: LwjglLayer + LwjglNet.runWithIO
    │   ├── Plugin.flix       # bin/fge plugin add netplay-core で配置（netplay-server は入れない）
    │   ├── Plugin/...
    │   └── Shared/...
    └── web/
        └── WebMain.flix      # ブラウザ版: WebLayer + WebNet.runWithIO
```

---

## 6. テスト方針と段階的実装・レビュー計画（Slices）

### テスト実行場所と独立性
- プラグインの `test/` はゲームの Mod を一切引かない独立テストとして書き、`examples/netplay-starter/server/`（`netplay-server` + `netplay-core` を `bin/fge plugin add` 済み）と `examples/netplay-starter/client/`（`netplay-core` のみ）で `../../../bin/flix test` を実行して PASS を確認する。
- `TestPluginNetplayServer.flix` は `LwjglNet` に依存せず、`port = 0` で自動空きポートを確保し `portOf` で取得したポートへ `java.net.Socket` の最小ループバック補助関数（`soTimeout = 5000ms` 必須）で接続し、`/health`・`Snap` → `Batch` 順序・上りコマンド反映・slow drop 切断を検証する。

### Slices と Claude 実態レビューの区切り
1. **Phase 0（完了・82/100 条件付き着工 OK）**: 本計画書 v3.1 で合意
2. **Slice 1**: `plugins/netplay-core/` 実装 ＋ `bin/fge plugin check` PASS ＋ 最小検証用 client プロジェクトで `TestPluginNetplayCore` PASS & `bin/fge export-web --draft --no-browser-check` により TeaVM Wasm（`classes.wasm.br`）生成成功 → **Claude 実態レビュー①**
3. **Slice 2**: `plugins/netplay-server/` 実装 ＋ `bin/fge plugin check` PASS ＋ `TestPluginNetplayServer`（`port = 0`・実ソケット 5 秒タイムアウト付き）PASS ＋ `plugins/README.md` 更新 → **Claude 実態レビュー②**
4. **Slice 3**: `examples/netplay-starter/`（`shared/` + `server/` + `client/` + `Dockerfile`）実装 ＋ PC（`LwjglNet`）とブラウザ（`WebNet` Wasm）の同時接続クロスプレイ実機検証（`PhysicsWorld3d` Snapshot 復元含む `StateHash` 一致）＋（オプショナル）Native バイナリ確認 → **Claude 最終実態レビュー③**

---

## 7. 非ゴール
- 複数ルーム／ロビーサーバー（1 プロセス = 1 ワールドで堅牢に完成させる）
- UDP / WebTransport（WebSocket で統一）
- 認証・Origin チェック・DB 永続化・TLS 終端（前段プロキシやゲーム固有層に任せる）
- 毎秒の定期 `StateHash` 配信による実行中 desync 検知（初期 `Snapshot` での照合とテストでの検証を優先し、定期照合は将来拡張）
