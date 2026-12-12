// Main — GPU ゼロの決定論マルチプレイゲームサーバーのエントリポイント。
// ゲーム固有ロジックは Shared.GameProtocol / Shared.GameWorld に閉じ、ここは Plugin.NetplayServer へ繋ぐだけ。
import java.lang.System
import java.util.Objects
use Plugin.NetplayServer.{GameHooks, ServerConfig}
use Shared.GameProtocol.GameCmd
use Shared.GameWorld.World

def envInt(name: String, fallback: Int32): Int32 \ IO =
    let raw = System.getenv(name);
    if (Objects.isNull(raw)) fallback
    else Int32.fromString(String.trim(raw)) |> Option.getWithDefault(fallback)

pub def main(): Unit \ IO =
    let cfg: ServerConfig = {
        port = envInt("PORT", 8080),
        maxConnections = envInt("MAX_CONN", 512),
        tickHz = envInt("TICK_HZ", 20)
        | Plugin.NetplayServer.defaultConfig()
    };
    let hooks: GameHooks[World, GameCmd] = {
        initialWorld = Shared.GameWorld.initialWorld(),
        decodeCmd = Shared.GameProtocol.decodeUplinkCmd,
        encodeCmd = Shared.GameProtocol.encodeCmd,
        onConnectCmd = Some(p -> GameCmd.Join(p#clientId)),
        onDisconnectCmd = Some(p -> GameCmd.Leave(p#clientId)),
        stepFrame = Shared.GameWorld.stepFrame,
        encodeSnapshot = Shared.GameWorld.encodeSnapshot,
        stateHashOf = Shared.GameWorld.stateHashOf
    };
    Plugin.NetplayServer.serve(cfg, hooks)
