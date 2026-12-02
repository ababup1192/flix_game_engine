// RenderCache.Internal.PassChain — pass を持つ 1 枚の絵の鍵を、pass を塗る前に作る（純粋に近い・鍵の式は呼ぶ側の keyOf）。
// ゲームからは呼ばない（RenderCache の中身。塗る道は HeadlessRender）。
pub mod RenderCache.Internal.PassChain {
    import java.security.MessageDigest
    import java.util.HexFormat

    /// 1 枚の絵の中の pass 1 枚ぶんの鍵の入力。name は pass の名前（後の pass と本編はこの名前で絵を貼る）、
    /// label は frame に出ない塗り方（形式・クリアの色・ターゲットの倍率と基準・書き出しの倍率）を 1 本の字にした物、
    /// frame はその pass を塗る命令（塗る道と同じ物を渡す）。
    pub type alias PassKeyInput = { name = String, label = String, frame = DrawHash.Frame }

    /// pass を宣言順に鍵にして、本編 last の鍵を返す。keyOf は「frame と、前の pass の名前 → 指紋」から frame の鍵を作る。
    /// 前の pass の絵の画素の代わりに、その pass の鍵（から作った指紋）を入れる — 画素は塗らないと分からない。
    /// どれか 1 つでも鍵を作れなければ None（呼ぶ側は今まで通り塗る）。
    // WhyNot: 前の pass の絵の画素を指紋にしない — それをやるには pass を全部塗る必要があり、鍵で省きたい費用を先に払う。
    // pass の絵は入力（命令・字・画像・TTF・前の pass）から一意に決まるので、入力の鍵で同じ物を指せる。
    pub def chainKey(passes: List[PassKeyInput], last: DrawHash.Frame,
                     keyOf: (DrawHash.Frame, Map[String, String]) -> Option[DrawHash.Key] \ IO): Option[DrawHash.Key] \ IO =
        match standInsOf(passes, Map.empty(), keyOf) {
            case None           => None
            case Some(standIns) => keyOf(last, standIns)
        }

    def standInsOf(passes: List[PassKeyInput], standIns: Map[String, String],
                   keyOf: (DrawHash.Frame, Map[String, String]) -> Option[DrawHash.Key] \ IO): Option[Map[String, String]] \ IO =
        match passes {
            case Nil       => Some(standIns)
            case p :: rest =>
                // 自分の履歴（RenderTarget.historyName）は読む pass にだけ渡る全画素透明の 1 枚で、中身は label だけで決まる。
                let withHistory = Map.insert(RenderTarget.historyName(p#name), sha256("fge-history/1\n${p#label}"), standIns);
                match keyOf(p#frame, withHistory) {
                    case None      => None
                    case Some(key) =>
                        let digest = sha256("fge-pass/1\n${p#label}\n${DrawHash.toHex(key)}");
                        let next = withHistory |> Map.insert(p#name, digest) |> Map.insert(SoftRaster.texelsName(p#name), digest);
                        standInsOf(rest, next, keyOf)
                }
        }

    def sha256(text: String): String \ IO =
        HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(text.getBytes("UTF-8")))
}
