# netplay-demo（GPU ゼロ 決定論マルチプレイ サーバー＆クライアント見本）

`plugins/netplay-core` と `plugins/netplay-server` を使った最小マルチプレイ構成です。  
**自分のオンラインゲームを始める時は、このフォルダをコピーして `shared/GameProtocol.flix` と `shared/GameWorld.flix` を差し替えて使います。**

## 構成

- `shared/` — サーバーとクライアントで完全共有する決定論ロジック（`GameProtocol.flix`・`GameWorld.flix`、`PhysicsWorld3d.toBytes`/`fromBytes` 対応）
- `server/` — GPU ゼロの権威サーバー（`src/Main.flix` は約 30 行。`Plugin.NetplayServer.serve` を呼ぶだけ）
- `client/` — PC（`LwjglNet`）とブラウザ Wasm（`WebNet`）で `GameClient.flix` を完全共有するクライアント
- `Dockerfile` — Java 25 JRE で `server/artifact/server.jar` を動かす GPU ゼロコンテナ

## サーバーのビルドと起動

Windows の新しい checkout では、`go/go.mod` 指定の Go を用意して、リポジトリのルートから PowerShell で実行します。初回の `fge.cmd` が CLI をビルドし、`engines install` がデモの `server/flix.toml` に指定された版のコンパイラ・JDK・エンジンパッケージを用意します。

```powershell
.\bin\fge.cmd engines install 0.136.0
Set-Location examples/netplay-demo
..\..\bin\fge.cmd server build
..\..\bin\fge.cmd server run
```

`build` は `server/artifact/server.jar` を生成します。`run` にはビルドも含まれるため、日常の開発では `run` だけで起動できます。macOS・Linux では同じフォルダから `../../bin/fge server run` を実行します。サーバーは既定でポート 8080 を使用し、Ctrl+C で終了します。

### Windows での動作確認

サーバーを起動したまま別の PowerShell から実行します。

```powershell
(Invoke-WebRequest -UseBasicParsing http://127.0.0.1:8080/health).StatusCode
```

HTTP 200 を確認したら、ビルド済みの Web クライアントを同じ PC のブラウザで開きます。接続先は `ws://127.0.0.1:8080/ws` です。2 枚のタブで開き、片方で移動したアバターがもう片方にも表示されることを確認します。サーバーを Ctrl+C で終了した後に同じコマンドで再起動できれば、ポートも解放されています。

## クライアント開発とテスト

リポジトリのルートから次を実行します。

```bash
make sync-engine-full
make -C examples/netplay-demo sync-lib
make -C examples/netplay-demo test
make -C examples/netplay-demo run-client
make -C examples/netplay-demo export-web
```

PC クライアントは WASD で移動、Space でジャンプ、B で物理箱を落とせます。

## プラグインを更新したとき

`plugins/netplay-core/` や `plugins/netplay-server/` を直したら次で同期します：

```bash
make -C examples/netplay-demo sync-plugins
```

> 将来サーバー雛形が 2 つ以上になるか、`make new-server` コマンドを追加する段階で `server-templates/` へ昇格する前提です。
