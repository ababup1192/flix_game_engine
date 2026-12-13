// Main — デスクトップ（JVM / LWJGL）クライアントのエントリポイント。
import java.lang.System
import java.util.Objects
use fge::{App, LwjglLayer, LwjglNet}

def envOr(name: String, fallback: String): String \ IO =
    let raw = System.getenv(name);
    if (Objects.isNull(raw) or String.isEmpty(String.trim(raw))) fallback
    else String.trim(raw)

pub def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        let wsUrl = envOr("WS_URL", "ws://127.0.0.1:8080/ws");
        let autoMove = envOr("AUTO_MOVE", "false") == "true";
        run {
            App.launchWithNet(GameClient.netStep, GameClient.app(wsUrl, autoMove))
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
          with LwjglNet.runWithIO
    }
