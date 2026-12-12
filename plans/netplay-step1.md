# ネットワークプレイ ステップ 1 計画書（インメモリ擬似サーバー検証）

## 1. 目的と全体ロードマップ

本計画書は、3D バーチャル空間（登録住人 500〜1,000 人規模）に向けたネットワーク基盤の**ステップ 1**を定義する。
本物のサーバーや 3D 描画を作り込む前に、1 プロセス内のインメモリ擬似サーバーと仮想時計を使って、**決定論的な同期の一致**と**通信量・コストの見積もり**を再現性のある形で検証する。

### 全体ロードマップ

| ステップ | やること | 主な検証内容 |
|---|---|---|
| **ステップ 1（本計画）** | 1 プロセス内のインメモリ擬似サーバー（Flix）でシミュレーション | 同期の一致（`StateHash`）、通信量の実測、Cloudflare コストの見積もり、二重実装テスト用の入出力 golden 出力 |
| **ステップ 2** | `cf` CLI のローカル開発環境（`cloudflare.config.ts` + ローカル `workerd` / Durable Objects・TypeScript）へ接続 | 実 WebSocket 疎通、**Flix と TypeScript の `FrameBatch` および `Snapshot` のバイト一致テスト**、ローカルでの bot 負荷試験 |
| **ステップ 3** | 本物の Cloudflare 無料枠へデプロイし、bot 30〜50 人を流す | DO 稼働時間（GB-s）・storage 書き込み・CPU 時間・リクエスト換算の実測と、ステップ 1 見積もり係数の補正 |
| **別枠（並行可能）** | クライアント単体での 3D 描画負荷計測 | 仮アバター 50〜100 体を動かした時の FPS・draw call 計測（通信とは独立） |

### engine 拡張の境界

- `Platform.Network` のような effect の追加、および 1 つの `World` へ複数人の入力を流す口は `engine/` の拡張にあたる。
- ステップ 1 では `engine/` と `engine_world/` に手を入れず、試作で形を固めてからエンジン拡張を別途相談する。

---

## 2. 試作の置き場・モジュール境界・最小 World

### 置き場

- `engine/` の外に独立した試作パッケージを置く（`examples/netplay_sim/`。`bin/fge check` / `bin/fge test` をそのまま回せる形）。
- 既存ゲームテンプレートは使わない。既存の `engine` / `engine_world` からは、決定性の部品である `StateHash`・`Hash01`・`PortableMath`・`Sort`（必要に応じて `Noise.hash2Unit`）のみを参照する。

### モジュール境界（ステップ 2 への接続を見据えた分離）

ステップ 1 の段階から、次の 2 つを別モジュールに分けておく：
- **`Relay`（純粋な中継役）**：接続セッション管理・重複/異常入力の Drop・フレーム番号の刻印・`FrameBatch` の正規化バイナリ出力を担当する。
- **`WorldAuthority`（`SimWorld` の計算と `Snapshot` 生成）**：`FrameBatch` を適用して `SimWorld` を進め、`Snapshot` のバイナリ出力と `StateHash` を計算する。
- ステップ 2 で TypeScript の DO へ移植する際は、**`Relay` と `WorldAuthority` の両方を移植し、`scenario-out.golden.bin`（`FrameBatch`）と `snapshot.golden.bin`（`Snapshot`）の両方でバイト一致を検証する**。

### 最小 World の形

平面（XZ 平面）の上をアバターが目的地へ移動するだけの小さな `World` にする。AOI（視界による絞り込み）は入れず、**全員が同じ World 全体を持ち、全体の一致を見る**。

- `AvatarState`:
  - `clientId: Int32`
  - `posX: Float64`, `posZ: Float64`
  - `targetX: Float64`, `targetZ: Float64`
  - `speed: Float64`（既定値 `4.0` m/s）
  - `active: Bool`（参加中か離脱済みか）
- `SimWorld`:
  - `frame: Int32`（現在の確定フレーム番号。初期状態は `frame = 0`・`avatars = Map.empty()`・`lastSeq = Map.empty()`）
  - `avatars: Map[Int32, AvatarState]`（`clientId` 昇順で走査）
  - `lastSeq: Map[Int32, Int32]`（各 `clientId` で最後に適用した `clientSeq`）

#### コマンド適用時の状態遷移（決定的な規則）

| コマンド | 対象が `avatars` に無い | 対象があり `active == true` | 対象があり `active == false` |
|---|---|---|---|
| `Join` | 初期位置 `(0.0, 0.0)`・`target = (0.0, 0.0)`・`speed = 4.0`・`active = true` で追加 | 無視（位置を維持） | `active = true` に戻す（位置は維持） |
| `Leave` | 無視 | `active = false` にする（`avatars` からは消さず残す） | 無視 |
| `MoveTo(tx, tz)` | 無視 | `targetX = tx`, `targetZ = tz` に更新 | 無視 |

- いずれのコマンドも、有効バッチとして適用された時点で `lastSeq[clientId] = clientSeq` を更新する。

#### 1 フレームの更新（固定刻み `dt = 1.0 / 20.0` 秒 = 20 Hz）

1. そのフレーム `f` の `FrameBatch` があれば、含まれるコマンドを順に適用する。
2. 全 `active == true` のアバターを `Map.mapWithKey` の 1 パスで `target` へ直進移動させる（1 件ずつ `Map.insert` しない）：
   - `dx = targetX - posX`, `dz = targetZ - posZ`
   - `dist = PortableMath.sqrt(dx * dx + dz * dz)`
   - `step = speed * dt`
   - `if (dist <= step)` なら `(posX, posZ) = (targetX, targetZ)` にスナップ（`dist == 0.0` や `speed == 0.0` での 0 除算・`NaN` を防ぐ）。そうでなければ `posX + dx * (step / dist)`, `posZ + dz * (step / dist)` へ進める。
3. `frame` を `f` に更新する。

#### 照合用ハッシュ（`StateHash` の手順・TS 移植仕様）

既存の `StateHash` のみを使う（新しい `WorldHash` は作らない）。TypeScript へ同じ計算を移せるよう、手順を以下に固定する：

- アルゴリズム：64-bit FNV-1a
  - 初期値：`h = -3750763034362895579i64`（符号なし `0xcbf29ce484222325`）
  - 乗数：`1099511628211i64`（`0x100000001b3`）
  - `combineInt64(word, h)`：`((h ^ word) * 1099511628211) mod 2^64`（TypeScript では `BigInt.asIntN(64, ...)`）
  - `combineInt32(word, h)`：`Int32` を符号拡張した `Int64` にして `combineInt64`
  - `combineBool(b, h)`：`true -> 1i64`, `false -> 0i64` を `combineInt64`
  - `combineFloat64(x, h)`：`x + 0.0` の IEEE 754 64-bit ビット列を `Int64` として `combineInt64`（`-0.0` は `+0.0` へ統合）
- 流す順序（`Map.toList` を作らず `Map.foldLeftWithKey` で直接畳み込む）：
  1. `frame`（`combineInt32`）
  2. `Map.size(avatars)`（`combineInt32`）
  3. `avatars` の全要素（`clientId` 昇順）それぞれについて：`clientId`（Int32）→ `posX`（Float64）→ `posZ`（Float64）→ `targetX`（Float64）→ `targetZ`（Float64）→ `speed`（Float64）→ `active`（Bool）
  4. `Map.size(lastSeq)`（`combineInt32`）
  5. `lastSeq` の全要素（`clientId` 昇順）それぞれについて：`clientId`（Int32）→ `seq`（Int32）

---

## 3. 先に決める 3 つの規則

シナリオを流す前に、一致判定の基準となる次の 3 規則を固定する。

### 前提：Transport イベントとゲームコマンドの分離

- **Transport イベント**：`Connect(clientId, sessionId)` / `Disconnect(clientId, sessionId)`（WebSocket の接続・切断に対応。`sessionId` の単調増加採番は外側である仮想回線 / 本番 DO Transport 層の責務とし、Pure `Relay` は渡された `sessionId` を受け取るだけにする）。
- **ゲームコマンド**：`Join` / `Leave` / `MoveTo(targetX, targetZ)`。
  - `Late Joiner`：`Connect`（`Snapshot` 受領）→ `Join` コマンド送信（`FrameBatch` で全員に反映）。
  - `Reconnecter`：切断中は `Leave` を送らない（アバターは `active = true` のまま歩き続ける）→ 新 `sessionId` で `Connect`（旧セッションを無効化し `Snapshot` 受領）→ `MoveTo` 再開。

### 規則 1：フレーム番号の押し方と、1 仮想フレーム `t` 内の実行順序

- **初期フレーム `t = 0` の扱い**：初期状態は `SimWorld(frame = 0)`（空）とする。**`t = 0` では手順 1（ステップ進行）を行わず、手順 2 から開始する。** `t >= 1` から手順 1〜4 を順に実行する。
- 中継サーバーは毎仮想フレーム `t` で必ず次の 1〜4 の順に処理する：
  1. **サーバー側 `SimWorld` の更新（`t >= 1` のみ）**：前のフレームで予約された `FrameBatch(t)` があれば適用し、無ければ空フレームとして 1 ステップ進め、サーバーの `SimWorld` を `frame = t` に確定する。
  2. **`Connect` の処理と `Snapshot` 返却**：フレーム `t` に到着した `Connect(clientId, sessionId)` を到着順に処理し、該当 `clientId` の有効セッションを `Some(sessionId)` に更新する（旧セッションがあれば無効化）。直後に、`SimWorld(frame = t)` の `Snapshot` をそのセッションの順序保証チャネルへ積む。
  3. **`Disconnect` と `ClientCommand` の検証・刻印**：フレーム `t` に到着した `Disconnect` と `ClientCommand` を入力ストリーム順に処理する。
     - `Disconnect(clientId, sessionId)` は `validSession[clientId] == Some(sessionId)` のときだけ有効セッションを `None` にする（同一フレームに新 `Connect` と旧 `Disconnect` が揃った場合の誤切断を防ぐ）。
     - 同一フレーム内で手順 2（`Connect`）を先に処理するため、ストリーム上で新 `Connect` より前に並んでいた旧セッションの `Command` は Drop される（意図した仕様。ステップ 2 の DO 側では 50ms 窓に貯めてから同じ順で処理する）。
     - 有効なコマンドには **`t + 1`** を適用フレームとして刻印し、同時に `Relay` 内部の `acceptedSeq[clientId]` を即座に更新する。
  4. **`FrameBatch(t + 1)` の確定と配信**：刻印されたコマンドが 1 件以上あれば、**`(clientId 昇順, clientSeq 昇順)`** に安定ソート（`Sort.sortStableWith`）して `FrameBatch(t + 1)` を組み、その時点で接続中の全セッションへ配信する。0 件のフレームでは `FrameBatch` を配信しない（イベント駆動）。

### 規則 2：遅れて届いた入力・異常入力の扱い

- **クライアント → サーバー側**：
  - 遅延で遅れて届いたコマンドでも過去のフレームへは差し込まず、到着フレーム `t` の **規則 1-3 に従い `t + 1` へ割り当てて受け入れる**。
  - 異常・不正パケットは次の**固定順**で検査し、最初に該当した 1 つの理由で**捨てる（Drop）**。**Drop したコマンドでは `acceptedSeq` を進めない**：
    1. **形式エラー（`DropMalformed`）**：バイナリ長さ不足・**余りバイトあり**・未知の `eventKind` / `cmdKind`・壊れた `Connect` / `Disconnect` をすべて `DropMalformed` として計上する（有効セッションに一致しない正常な `Disconnect` は `DropInvalidSession` として計上する）。
    2. **セッション不一致（`DropInvalidSession`）**：`validSession[clientId] != Some(sessionId)`（未接続・切断前・旧セッション）。
    3. **連番エラー（`DropStaleSeq`）**：`clientSeq <= acceptedSeq[clientId]`（未登録 `clientId` の既定値は `0` とし、`clientSeq >= 1` を受理する。重複・順序逆転を弾く）。※ `clientSeq` は `sessionId` を跨いでも `clientId` 単位で単調増加とし、再接続時は `Snapshot.lastSeq[clientId] + 1` 以上を送る。
    4. **非有限数（`DropNonFinite`）**：`MoveTo` の `targetX` または `targetZ` が `NaN` または `±Infinity`。
  - 検査を通過した `MoveTo` の `-0.0` は、`Relay` が `FrameBatch` 出力前に `x + 0.0` で `+0.0` へ正規化する（Flix と JS `DataView` のバイト一致を保つため）。
- **サーバー → クライアント側**：
  - WebSocket（TCP）相当の順序保証付き（FIFO）配信を前提とする。
  - 遅延で `FrameBatch(f)` の到着が遅れた場合、クライアントは現在の `SimWorld.frame` から `f - 1` まで空フレームを 1 つずつ進めた後、`f` に `FrameBatch(f)` を適用する（フレームを飛ばさない）。

### 規則 3：途中参加・再接続の `Snapshot` の中身と境界・DO Hibernation の扱い

フレーム `t` の `Connect` に対して返される `Snapshot` は、`SimWorld(frame = t)` の確定状態そのものである。

- `Snapshot` に含めるもの：
  - `snapshotFrame: Int32`（`= t`）
  - `avatars: List[AvatarState]`（`clientId` 昇順）
  - `lastSeq: List[(Int32, Int32)]`（`clientId` 昇順。`Relay` の `acceptedSeq` と一致）
  - `expectedHash: Int64`（`snapshotFrame` 時点の `StateHash`）
- 規則 1 の実行順序（② `Snapshot(t)` 送信 → ③④ `FrameBatch(t + 1)` 送信）と FIFO チャネルにより、途中参加・再接続クライアントは必ず **`Snapshot(t)` を受け取った後に `t + 1` 以降の `FrameBatch` を受け取る**。
- **空フレーム終了時の扱い**：
  - 最終フレーム `F_end` の照合前には全 Verifier を明示的に `advanceTo(F_end)` で空ステップさせてから比較する（ステップ 2 以降の実ゲームでは、無操作時に移動中キャラが画面上で止まらないようクライアント側のローカル進行または定期ハートビートを別途設計する）。
- **ステップ 2 での DO Hibernation と `SimWorld` 復元の整合（重要）**：
  - DO が Hibernation に入るとメモリ上の `SimWorld` と `acceptedSeq` は消えるため、**毎バッチ（20Hz）の storage 書き込みは行わない**（書き込み無料枠 10 万行/日を即座に超えるため）。
  - 代わりにステップ 2 では、**「最後の入力から一定時間（例：10 秒）経過して眠る直前／全員退出時／60 秒ごとのチェックポイント」にだけ `SimWorld` と `acceptedSeq` を DO SQLite storage へ 1 回保存し、Hibernation 復帰時は storage から読み直す**設計を前提とする。この storage 書き込み回数も §6 の見積もりに含める。

---

## 4. 入力の列と正規化バイト表現（二重実装の一致テスト用）

ステップ 1（Flix）とステップ 2（TypeScript / DO）が**バイト単位で完全に同じ出力を返すこと**を検証するため、3 つのバイナリ形式を定義する。エンディアンはすべて **Big-Endian**、`Float64` は **IEEE 754 64-bit 生ビット**。

- **重要**：`scenario-in.bin` には異常入力テストのため**生の `-0.0`・`NaN`・`±Infinity`・長さ不足・未知 `kind` をそのまま格納してよい**。正規化済み（`-0.0 -> +0.0`・非有限排除済み）を保証するのは出力側の `scenario-out.golden.bin` と `snapshot.golden.bin` である。

### 1) 入力ログ：`scenario-in.bin`

先頭に固定ヘッダー（16 バイト）を置き、以降に**イベントが 1 件以上あるフレームのチャンクのみ**を `arrivalFrame` 狭義単調増加で並べる（空フレームは省略する 1 通りに固定。読み手は単調増加を検証する）。

- ヘッダー：`magic`（`"FGEN"`, 4B）+ `version`（`1`, Int32, 4B）+ `seed`（Int32, 4B）+ `totalFrames`（Int32, 4B）
- フレームチャンク：`arrivalFrame`（Int32, 4B）+ `eventCount`（Int32, 4B）+ `events[eventCount]`
- 各 `event`：`byteLen`（Int32, 4B・長さ不足パケットの再現を可能にするため明示）+ `rawEventBytes[byteLen]`
- 正常な `rawEventBytes` の中身：`eventKind`（UInt8, 1B: `1=Connect`, `2=Disconnect`, `3=Command`）+ `clientId`（Int32, 4B）+ `sessionId`（Int32, 4B）+ `body`（`Command` のみ：`clientSeq (4B)` + `cmdKind (1B: 1=Join, 2=Leave, 3=MoveTo)` + `MoveTo` のみ `targetX (8B)` + `targetZ (8B)`）
- 各フレーム内の処理は規則 1 の通り `Connect`（手順 2）→ `Disconnect`・`Command`（手順 3・到着順）で行う。

### 2) 出力ログ：`scenario-out.golden.bin`（`FrameBatch` の連結列）

- 各 `FrameBatch`：`frame`（Int32, 4B）+ `count`（Int32, 4B）+ `commands[count]`
- 各 `command`：`clientId (4B)` + `sessionId (4B)` + `clientSeq (4B)` + `cmdKind (1B)` + `payload`（`MoveTo` のみ正規化済み `targetX (8B)` + `targetZ (8B)`）。`(clientId 昇順, clientSeq 昇順)` で整列済み。

### 3) スナップショットログ：`snapshot.golden.bin`（`Snapshot` の連結列）

`Connect` が発生するたびにサーバーが返した `Snapshot` を順に連結した列：
- `targetClientId`（Int32, 4B）+ `targetSessionId`（Int32, 4B）+ `snapshotFrame`（Int32, 4B）
- `avatarCount`（Int32, 4B）+ `avatars[avatarCount]`（`clientId` 昇順：各 `clientId (4B)` + `posX (8B)` + `posZ (8B)` + `targetX (8B)` + `targetZ (8B)` + `speed (8B)` + `active (1B: 0 or 1)`）
- `lastSeqCount`（Int32, 4B）+ `lastSeq[lastSeqCount]`（`clientId` 昇順：各 `clientId (4B)` + `seq (4B)`）
- `expectedHash`（Int64, 8B）

### 二重実装テストと自己再生テスト

- ステップ 1 自身でも、**`scenario-in.bin` だけを読み直して `Relay` + `WorldAuthority` を再実行し、`scenario-out.golden.bin` と `snapshot.golden.bin` にバイト一致すること**をテストする（ランナーの内部状態に依存していない証明）。
- 書き出しは `List[Int8]` を使わず `java.nio.ByteBuffer` / ストリームで直接行う。リポジトリへコミットする golden は小規模シナリオのみとし、500 人分の `.bin` はコミットしない。

---

## 5. 仮想時計・seed・bot と照合役の分け方

### 仮想時計と決定性

- 実時間（`System.nanoTime` / `wallTimeMillis` / スレッドの sleep）は一切使わない。
- すべての時刻は**仮想フレーム番号 `t: Int32`**（0 から `totalFrames` まで 1 ずつ進める）で表す。
- 乱数には `Hash01.at(index, channel)` を基本として使い、`seed` を混ぜる式を固定する（例：`index = frame * 1009 + clientId`, `channel = seed * 31 + purposeTag`）。もし 500 人 × 12,000 フレームで偏りや衝突が確認された場合は、同じ決定性コア部品の `Noise.hash2Unit(frame, clientId, seed ^ purposeTag)` へ差し替える。

### 順序保証つき仮想回線（TCP / WebSocket 相当）

- クライアントごと（上り・下りそれぞれ）に `lastDeliverFrame` を持ち、ジッタ付き遅延の到着フレームを次で計算する：
  - `deliverFrame = Int32.max(lastDeliverFrame, sendFrame + delay)`
- 下りの配信パケット（`Snapshot` / `FrameBatch`）には宛先 `sessionId` を付与し、クライアント（Verifier）は**自分の現在有効な `sessionId` と一致しないパケットを無視する**（切断前に送られた旧セッション宛てパケットの誤適用を防ぐ）。
- 滞留パケットは `Map[Int32, List[...]]`（`deliverFrame` キーのバケット）で管理し、**先頭へ `::` で積んで取り出し時に `List.reverse` し、処理済みバケットは `Map.remove` で消す**（二乗コストとメモリ滞留を防ぐ）。

### bot と照合役（Verifier）の役割分担

1. **bot 群（例：50 / 200 / 500 人）**：
   - **`SimWorld` を持たない・計算しない**。
   - 仮想フレームごとに `Hash01` で `MoveTo` / `Join` / `Leave` を生成して仮想回線へ投げるだけ。
   - 受信側も `FrameBatch` を bot ごとに複製・再シリアライズせず、バッチごとに 1 回計算したバイト長と通数だけを統計カウンタに積む。
2. **照合役（Verifier：4 人固定）**：
   - 全員の `FrameBatch` を受け取って実際に `SimWorld` を進め、フレームごとの `StateHash` を `Option[Int64]` で記録する（参加前・切断中は `None`）。
   - 次の 4 パターンを必ず含める：
     1. **最初からいる人（Baseline）**：フレーム 0 で `Connect` + `Join`、低遅延（片道 1 フレーム）、切断なし。
     2. **途中から入った人（Late Joiner）**：中盤（例：40% 時点）で `Connect`（`Snapshot` 受領）→ `Join` 送信で追従。
     3. **遅延が大きい人（High Latency）**：大きい片道遅延＋ジッタ（例：片道 6〜15 フレーム、FIFO 順序維持）。
     4. **切れて戻った人（Reconnecter）**：フレーム 0 で `Connect` + `Join`、中盤で一定期間（例：100 フレーム）`Disconnect` 後、新 `sessionId` で `Connect`（`Snapshot` 受領）して復帰。

### 一致判定（合格条件）

- **サーバー（`WorldAuthority`）のフレームごとの `StateHash` を正解**とし、4 人の Verifier 全員がオンラインかつ追いつき済みの共通チェックポイント `F_check`、およびドレイン期間後に全員を `advanceTo(F_end)` で進めた最終フレーム `F_end` において、**4 人全員とサーバーの `StateHash` が完全に一致すること**。
- 不一致が起きた場合は、サーバーの履歴と照合して最初にズレたフレーム番号・各照合役のハッシュ・差分のある `clientId` を出力して失敗する。

---

## 6. シナリオと取る数字（実測と見積もりの区別）

### 実行の分け方（テストとベンチの分離）

- `bin/fge test` に入れる自動テストは**小規模シナリオ**（例：20 人・500 フレーム、異常入力注入、バグ検知テスト、golden 自己再生テスト）に絞って高速に回す。
- 50 / 200 / 500 人 × 12,000 フレーム（仮想 10 分相当）の 27 通り（人数 3 × アクティブ率 3 × 操作頻度 3）の計測は、別の `main` ランナーから実行する。

### 基本シナリオの条件軸

- **参加人数**：50 人 / 200 人 / 500 人
- **アクティブ率**：20% / 50% / 100%
- **操作頻度（サーバーに影響のある動きの間隔）**：平均 2 秒に 1 回 / 6 秒に 1 回 / 15 秒に 1 回
- **異常入力注入シナリオ**：旧 `sessionId`・重複/逆転 `clientSeq`・`NaN`/`Infinity`・`-0.0`・未知 `kind`・長さ不足パケットを意図的に混ぜ、規則 2 の Drop 優先順と `acceptedSeq` 非進行・`-0.0` 正規化を検証する。

### 取る数字

#### A. 正確に数えられる数字（実測値）

- **同期結果**：サーバー＋照合役 4 人の `StateHash` 一致/不一致（＋不一致時の初回フレーム）
- **総受信メッセージ数**：クライアント → サーバーの総通数（および理由別 Drop 件数 4 種）
- **総配信メッセージ数**：サーバー → クライアントの総通数（1 対 N 展開後）
- **通信量・帯域**：サーバー送信総バイト数、`Snapshot` の平均/最大バイト数、1 クライアントあたりの平均/ピーク受信帯域（KB/s）
- **バッチ統計**：1 フレームあたりの最大コマンド数、コマンドが発生したフレームの割合

#### B. 仮定に基づく数字（見積もり：ステップ 2〜3 で実測補正する前提）

- **Cloudflare DO 換算リクエスト数（見積もり）**：
  - WebSocket Hibernation の 20 受信 = 1 リクエスト換算＋接続/再接続（Upgrade）は 1 回 = 1 DO リクエスト＋1 Worker リクエスト（非割引）。keepalive ping は `setWebSocketAutoResponse` を使い非課金とする前提。
  - **24 時間換算**（負荷が 1 日中一定という上限仮定）と、**1 日 2 時間ピーク稼働＋残り 22 時間無人**の 2 パターンで出力する。
- **DO 稼働時間 GB-s（見積もり）**：
  - **仮定**：「サーバー側 tick ループ無し（50ms バッチ集約は最初の入力到着時のみ in-memory `setTimeout`、`storage.setAlarm` は使わない）。直前のメッセージ処理から **10 秒間**（200 仮想フレーム）新しい入力が無ければ Hibernation で眠る」と仮定して、起きている合計秒数 × 0.125 GB を推定。
  - （注：全員合わせた入力レートが **0.1 通/秒**を超えるとほぼ常時起床となるため、常時稼働時は 1 DO で約 10,800 GB-s/日となり、無料枠 13,000 GB-s/日 に収まるのは事実上 1 部屋まで。この線を数字で確認する。）
- **DO SQLite storage 書き込み回数（見積もり）**：
  - 規則 3 のチェックポイント保存（例：60 秒に 1 回＋Hibernation 直前／全員退出時）の推定書き込み行数（無料枠 10 万行/日 との比較）。
- **ステップ 1（JVM）では測れないもの（ステップ 2〜3 で実測）**：
  - **CPU 時間および 1 DO のファンアウト処理限界**：500 人へ 20Hz で配る場合は最大約 10,000 `ws.send()`/秒 になり、コストより先に 1 スレッド DO の CPU 制限・処理限界に当たるリスクがある。これはステップ 2〜3 で実測する。

### ステップ 2 以降の宿題（ステップ 1 のスコープ外）

- 切断したまま戻らないアバターのタイムアウト離脱（自動 `Leave`）。
- `frame: Int32` は 20Hz で約 3.4 年で桁あふれするため、長寿命 DO にする場合は `Int64` 化または部屋リセット規則を決める。
- Hibernation 復帰時に「眠っていた間のフレーム経過」を実時間から逆算して空ステップで追いつくか、イベント駆動で進めるかの規則をステップ 2 で確定する。

---

## 7. ステップ 1 の完了条件

1. 最小 `SimWorld`、Pure `Relay`、`WorldAuthority`、順序保証つき仮想回線、bot、照合役 4 人が `examples/netplay_sim/` でビルド・テスト通過する（`Sort.sortStableWith`・`Map.mapWithKey` など `docs/flix-conventions.md` の二乗回避・予約語規約を守る）。
2. 同じ `seed` で 2 回実行したとき、出力されるハッシュと全計測値が完全に一致する（再現性の確認）。
3. 小規模テスト（`bin/fge test`）および 50 / 200 / 500 人ベンチランナーで、サーバーと照合役 4 人（初期・途中参加・高遅延・切断復帰）の `StateHash` が一致する。
4. 異常入力注入テスト（長さ不足・未知 `kind`・旧 `sessionId`・重複/逆転 `clientSeq`・`NaN`/`Infinity`・`-0.0`）で、Drop 優先順・`acceptedSeq` 非進行・`-0.0` 正規化が仕様通りに動作し `StateHash` が一致する。
5. 意図的にバグを入れた逆テストで検知できること：
   - 同一クライアント内の `Join -> MoveTo` が 1 バッチ内で逆転するバグ、または受け取る人ごとに順番が違うバグ、または `Snapshot` の `lastSeq` 欠落で `StateHash` 不一致が検知される。
   - 別クライアント間の並び順バグは `scenario-out.golden.bin` とのバイト比較で検知される。
6. `scenario-in.bin` だけを読み直して `Relay` + `WorldAuthority` を再実行し、`scenario-out.golden.bin` および `snapshot.golden.bin` とバイト単位で完全一致する。
7. 実測値（通数・帯域・`Snapshot` サイズ）と見積もり値（DO リクエスト・GB-s・storage 書き込み）が表形式でレポート出力される。
