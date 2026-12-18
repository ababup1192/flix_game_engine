// サーバー起動時に GameHooks と接続上限を渡し、戻り値から Plugin.NetplayServer.portOf でポートを取得します。
// 終了時は同じハンドルを Plugin.NetplayServer.stop に渡します。
pub mod NetplayServerExample {
    pub def startSession(limit: Int32, hooks: Plugin.NetplayServer.GameHooks[world, cmd]): Plugin.NetplayServer.ServerHandle \ IO =
        let cfg = { port = 0, maxConnections = Int32.max(1, limit) | Plugin.NetplayServer.defaultConfig() };
        Plugin.NetplayServer.start(cfg, hooks)
}
