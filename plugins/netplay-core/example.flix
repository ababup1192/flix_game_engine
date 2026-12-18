// クライアントの入力送信時に、接続内で増加する連番とエンコード済みの入力を渡します。
// 戻り値をバイナリで送り、サーバー側では Plugin.NetplayCore.decodeUplink で検証します。
pub mod NetplayCoreExample {
    pub def inputPacket(sequence: Int32, input: Vector[Int8]): Vector[Int8] =
        Plugin.NetplayCore.encodeUplink(bytes -> bytes, sequence, input)
}
