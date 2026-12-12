// Shared.GameProtocol — サーバーとクライアントで完全共有するゲームコマンド定義とバイナリ変換。
// JVM と TeaVM Wasm の両方で動作する（java.lang.Double のみ使用）。
pub mod Shared.GameProtocol {
    use Plugin.NetplayCore.{ClientId, DropReason}
    use Plugin.NetplayCore.Internal.Codec

    pub enum GameCmd with Eq, ToString {
        case Join(ClientId)
        case Leave(ClientId)
        case MoveTo(Float64, Float64)
        case Jump
        case DropBox(Float64, Float64)
    }

    pub def encodeCmd(cmd: GameCmd): Vector[Int8] =
        match cmd {
            case GameCmd.Join(cid) => region rc {
                let buf = Array.repeat(rc, 5, 0i8);
                Array.put(1i8, 0, buf);
                discard Codec.writeI32(cid, buf, 1);
                Array.toVector(buf)
            }
            case GameCmd.Leave(cid) => region rc {
                let buf = Array.repeat(rc, 5, 0i8);
                Array.put(2i8, 0, buf);
                discard Codec.writeI32(cid, buf, 1);
                Array.toVector(buf)
            }
            case GameCmd.MoveTo(x, z) => region rc {
                let buf = Array.repeat(rc, 17, 0i8);
                Array.put(3i8, 0, buf);
                let p1 = Codec.writeF64(x, buf, 1);
                discard Codec.writeF64(z, buf, p1);
                Array.toVector(buf)
            }
            case GameCmd.Jump =>
                Vector#{ 4i8 }
            case GameCmd.DropBox(x, z) => region rc {
                let buf = Array.repeat(rc, 17, 0i8);
                Array.put(5i8, 0, buf);
                let p1 = Codec.writeF64(x, buf, 1);
                discard Codec.writeF64(z, buf, p1);
                Array.toVector(buf)
            }
        }

    def readFinite(pos: Int32, bs: Vector[Int8]): Result[DropReason, (Float64, Int32)] =
        match Codec.readF64(pos, bs) {
            case Err(_) => Err(DropReason.PayloadMalformed)
            case Ok((v, nextPos)) =>
                if (Codec.isFinite(v)) Ok((v, nextPos))
                else Err(DropReason.NonFinite)
        }

    pub def decodeCmd(bs: Vector[Int8]): Result[DropReason, GameCmd] =
        let len = Vector.length(bs);
        if (len < 1) Err(DropReason.PayloadMalformed)
        else {
            let tag = Vector.get(0, bs);
            if (tag == 1i8 and len == 5) {
                match Codec.readI32(1, bs) {
                    case Ok((cid, _)) => Ok(GameCmd.Join(cid))
                    case Err(_)       => Err(DropReason.PayloadMalformed)
                }
            } else if (tag == 2i8 and len == 5) {
                match Codec.readI32(1, bs) {
                    case Ok((cid, _)) => Ok(GameCmd.Leave(cid))
                    case Err(_)       => Err(DropReason.PayloadMalformed)
                }
            } else if (tag == 3i8 and len == 17) {
                forM ((x, p1) <- readFinite(1, bs);
                      (z, _)  <- readFinite(p1, bs)) yield GameCmd.MoveTo(x, z)
            } else if (tag == 4i8 and len == 1) {
                Ok(GameCmd.Jump)
            } else if (tag == 5i8 and len == 17) {
                forM ((x, p1) <- readFinite(1, bs);
                      (z, _)  <- readFinite(p1, bs)) yield GameCmd.DropBox(x, z)
            } else {
                Err(DropReason.PayloadMalformed)
            }
        }

    /// サーバー上り入力用デコーダ（クライアントによる Join / Leave のなりすましを禁止）。
    pub def decodeUplinkCmd(bs: Vector[Int8]): Result[DropReason, GameCmd] =
        match decodeCmd(bs) {
            case Ok(GameCmd.Join(_))  => Err(DropReason.PayloadMalformed)
            case Ok(GameCmd.Leave(_)) => Err(DropReason.PayloadMalformed)
            case other                => other
        }
}
