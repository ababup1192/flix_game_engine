# netplay-demo（GPU ゼロ 決定論マルチプレイ サーバー＆クライアント見本）

`plugins/netplay-core` と `plugins/netplay-server` を使った最小マルチプレイ構成です。  
**自分のオンラインゲームを始める時は、このフォルダをコピーして `shared/GameProtocol.flix` と `shared/GameWorld.flix` を差し替えて使います。**

## 構成

- `shared/` — サーバーとクライアントで完全共有する決定論ロジック（`GameProtocol.flix`・`GameWorld.flix`、`PhysicsWorld3d.toBytes`/`fromBytes` 対応）
- `server/` — GPU ゼロの権威サーバー（`src/Main.flix` は約 30 行。`Plugin.NetplayServer.serve` を呼ぶだけ）
- `client/` — PC（`LwjglNet`）とブラウザ Wasm（`WebNet`）で `GameClient.flix` を完全共有するクライアント
- `Dockerfile` — Java 25 JRE で `server/artifact/server.jar` を動かす GPU ゼロコンテナ

## 動かし方

```bash
# 1. リポジトリ根で最新の engine_full を同期（初回またはエンジン更新時）
make sync-engine-full
make -C examples/netplay-demo sync-lib

# 2. テスト実行（client 11件 + server 20件 = 全 31件）
make -C examples/netplay-demo test

# 3. サーバー起動（GPU ゼロ・PORT=8080・/health 付き）
make -C examples/netplay-demo run-server

# 4. 別ターミナルで PC クライアント起動（WASD:移動 / Space:ジャンプ / B:物理箱を落とす）
make -C examples/netplay-demo run-client

# 5. ブラウザ（TeaVM Wasm）版書き出し
make -C examples/netplay-demo export-web
```

## プラグインを更新したとき

`plugins/netplay-core/` や `plugins/netplay-server/` を直したら次で同期します：

```bash
make -C examples/netplay-demo sync-plugins
```

> 将来サーバー雛形が 2 つ以上になるか、`make new-server` コマンドを追加する段階で `server-templates/` へ昇格する前提です。
