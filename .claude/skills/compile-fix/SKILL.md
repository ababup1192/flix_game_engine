---
name: compile-fix
description: "Flix のコンパイルエラー（予約語・import の位置・エフェクト・Channel・Java 例外・パターン網羅・Float32/64）を既知の落とし穴と照合して直す。bin/fge check・bin/fge test（make check / make test）が失敗したとき、E3138 などのエラー番号や Parse error・Unable to unify・Non-exhaustive match のような原因の見えないエラーが出たときに使う。"
allowed-tools: Read, Grep, Glob, Bash
sync: 2026-10-26
---

# Flix コンパイルエラー診断

## 手順

0. **型・引数・名前のエラー (Undefined name / Unexpected type / Unable to unify 等) は、
   まず engine の `docs/api-digest.md`（全 pub 宣言のダイジェスト。`bin/fge api <名前>` で
   1 行でも引ける）で正しいシグネチャを確かめる** — ソースの grep や unzip より先。
1. エラーメッセージを確認する（ユーザー提示 or `bin/fge check`（型検査だけ・一番速い）/ `bin/fge test` を実行。macOS と Linux では `make check` / `make test` でもよい）
2. 下記の「既知の落とし穴リスト」と照合する
3. 該当する場合は修正方法を提示する
4. 該当しない場合は、エラー箇所と関連する型定義を読んで診断する（ゲームの宣言は
   `bin/fge refactor show <Mod.T>` で本文だけ引く。ファイルを丸ごと読まない）

補足: `bin/fge check` の失敗出力は `bin/fge explain-error` が 2,500 字までに絞る（ファイルごとの根・use 漏れの Mod 畳み・
予約語・近い名前・処方箋を 1 行ずつ）。全文は `.test-logs/check.log`。1 件だけ全文で読むなら
`bin/fge explain-error --at <file:行>`（ファイルごとは `--at <file>`）。連鎖の疑いと言われた件は、根を直してから見直す。

## 既知の落とし穴リスト

- `Unexpected character '%'` は剰余の演算子を確認。Int32 の番号を正の個数 n で繰り返す場合は `Int32.modulo(i, n)`。

### 1. 予約語の使用（パースエラー）

**症状**: `Unexpected token` / `Parse error` が変数名や import 文で発生

**修正**: 予約語（`handler`, `run`, `spawn`, `region`, `inject`, `project`, `solve`。0.80 では `do` と `resume` は予約語でない）を識別子に使わない。別の単語か 2 単語以上で命名する。変数・関数名だけでなく**レコードのフィールド名**（`{ spawn = Cell }` 等）でもパースエラーになる。ゲームで踏みやすいのは `spawn`（湧き位置）と `run`（走り・実行）— `start` / `walkR` などへ逃がす。全量は `bin/lint-rules/flix-reserved.json`。

### 2. import の位置（スコープエラー）

**症状**: Java クラスが見つからない / `Unresolved type`

**修正**: Java の import をモジュール直下（関数の外）に移動する。例は `flix-docs/reference.md` の「Channel と Java interop」。

### 3. Channel API の引数（型エラー）

**症状**: `Channel.buffered` で型が合わない / Region 関連エラー

**修正**: `Channel.buffered(rc)` → `Channel.buffered(size)`。戻り値は `(Sender[t], Receiver[t])`。例は `flix-docs/reference.md` の「Channel と Java interop」。

### 4. try-catch の例外型（型エラー）

**症状**: `##java.io.IOException` が見つからない

**修正**: `##` プレフィックスを外し、`import java.io.IOException` してからクラス名で使う。例は `flix-docs/reference.md` の「Channel と Java interop」。

### 5. エフェクトの伝播忘れ（型エラー）

**症状**: 関数の戻り値型でエフェクトが合わない

**原因**: 呼び出し先のエフェクトを関数シグネチャに含めていない

**修正**: 関数の型注釈にエフェクトを追加する（`\ IO + ef` など）。不明なら型注釈を外して推論に任せる。

### 6. パターンマッチの網羅性（警告/エラー）

**症状**: `Non-exhaustive match`

**修正**: 不足している case を足す。Doc 由来の String で分岐しているなら、読み込む所で enum へ変えて網羅性を効かせる（engine の `docs/flix-conventions.md`「型の設計」）。

### 7. List/Set/Map リテラルの型推論失敗

**症状**: `Unable to unify` / 空リテラルで型が決まらない

**原因**: `Nil` や `Set.empty()` だけでは型が推論できないことがある

**修正**: 型注釈を付ける（例: `(Nil: List[Int32])`）、または要素付きで初期化。

### 8. Float32 と Float64 の食い違い

**症状**: `Expected Float32 but got Float64`

**原因**: `1.0` は Float64。Float32 が出るのは GL / OpenAL / STB を呼ぶ境界の内側だけで、
engine の pub 面（型・関数・eff の op）に Float32 は無い。

**修正**: ゲーム側のコードで出たなら、`f32` を足す前に Float64 のまま渡せる口を探す。
engine の中で境界の内側を書いているなら `1.0f32` のようにサフィックスを付ける。

### 9. engine の名前が見つからない（Flix 0.78 の mount）

**症状**: engine の名前で `Undefined name 'App.run'`（E2136）・
`Undefined type 'Color'`（E2916）が大量に出る

**修正**: `bin/fge engine-uses` で mod ごとに `use fge::{...}` を足す（mount は toml）。
手で書くなら use は mod の中に置く（ファイル直下の use は mod へ届かない）。
engine の非 pub の mod は届かない（`InaccessibleModule`）。

### 10. 多相 effect の型引数（E6795・E3442）

**症状**: `Mismatched type arguments for effect`・
`Illegal polymorphic effect constructor`・`key not found: (ToString,…)` で落ちる

**修正**: 1 つの関数の中で同じ effect は 1 つの型だけ。型ごとに関数を分ける。
effect の型変数（`ef[t]`）には型を当てない。型引数に trait の制約を付けた
ハンドラはコンパイラが落ちるので、写す関数を引数で渡す。一発の音を Loop へ・
鳴り続ける音を Sfx へ渡すと、ここ（E6795）で止まる。enum を見直す。

### 11. 依存の manifest（パッケージ管理）

**症状**: `Missing repository`・`Illegal package key` で依存の解決が止まる

**修正**: flix.toml の `[package]` は version・flix・repository の 3 キーだけ。
依存される側は repository が要る。

### 12. mod と同名の enum の pub（Flix 0.78）

**症状**: `Companion 'X' of non-public module 'X' cannot be 'pub'`（E9491）・
`Companion 'X' of public module 'X' must be 'pub'`（E5848）

**修正**: mod と同名の enum（companion）の pub は mod にそろえる。
外から作らせたくないなら、別の名前の非 pub の enum + `pub type alias` にする。

### 13. 1 つを返す関数をリストの所へ渡す（型エラー）

**症状**: `Unexpected type: expected 'List[PlacedItem]', found 'PlacedItem'`

**原因**: `TextDraw.centeredAt` のように描き物を 1 つ返す関数を、`List[Render.PlacedItem]` を返す def の本文や `ZStack.leaf` にそのまま置いた。

**修正**: `TextDraw.centeredAt({ … }) :: Nil` のように 1 要素のリストで包む。返す型は `bin/fge refactor show <Mod.名前>` で先に見る。

### 14. 標準ライブラリに無い名前（E2136）

**症状**: `Undefined name 'Option.isSome'`・`'Option.orElse'`・`'Float64.sqrt'`・`'Float64.sin'` など

**原因**: 他の言語の名前で書いた。Flix の Option に isSome・orElse は無く、Float64 に数学の関数は無い。

**修正**: `Option.nonEmpty`・`Option.isEmpty`・`Option.getWithDefault`。数学は engine の `Num`（`use fge::{Num}`。`Num.sqrt`・`Num.sin`・`Num.pi()`）。engine の名前は `bin/fge api <名前>` で有無を先に引く。

### 15. Java 呼び出しの型が決まらない（JvmToType）

**症状**: `Unable to unify the types: 't0' and 'JvmToType(j0)'`

**原因**: Java のメソッドを連鎖で呼んだ（`a.b().c()`）・Java へ渡す関数値の引数の型が決まらない。

**修正**: 連鎖を 1 文ずつ `let` に分ける。Java へ渡す関数値は引数の型を書いて包む（`i -> argbAt(gl, i)`）。

### 16. Region と Read / Write ヒープエフェクト（E3484 / E3497 / E6216）

**症状**:
- `E3484`: `expected an effect but found a region`（`\ r` をエフェクト位置に書いた）
- `E3497`: `expected a region but found an effect`（`[r: Eff]` や `Array[T, IO]` を書いた）
- `E6216` / `E6218`: `Unexpected effect 'Read'/'Write' in function declared as {'IO'}`（`Static` リージョンや Java 配列を `\ IO` の中で使った）

**修正**:
- kind 注釈は `[r: Region]`、配列のグローバルリージョンは `Static` または `Global` にする。
- ローカルリージョンのエフェクトは `\ Read[r]`・`\ Write[r]`・`\ Read[r] + Write[r]` で書く（配列確保も `Write[r]`）。
- `Static` や Java 配列を `\ IO` の関数・クロージャ内で触る箇所は `unsafe { Read[Global], Write[Global] } as IO { ... }` で包む（多相エフェクト `ef` を持つ関数は全体ではなく `Static` 操作だけ局所的に包む）。
