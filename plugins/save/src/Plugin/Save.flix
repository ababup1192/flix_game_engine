// Plugin.Save — セーブ 1 枠の読み書き。値 ⇄ JSON の 2 関数（Codec）を渡すと、版つきの包み・
// 古い版と壊れた字の控え・未来の版を上書きしない決め・書けない時の警告を引き受ける。
// 流れ: 起動で load（World の pending の初めの値と読んだ結果が返る）→ 宿などで request → output が書く。
// 前のセーブを消さない決め（docs/save-compat.md の 5・6）は門（Gate）が持つ:
//   Open = そのまま書ける・Keep = 書く前に読んだ字を控えへ写す・Block = 未来の版か読めない物なので書かない。
//
// 例（Toy = (hp, name) の値を 1 枠に保存する）:
//   toJson(t)   = JsonCodec.encodeObject(("hp", JsonCodec.encodeInt(fst(t))) :: ("name", JsonCodec.encodeString(snd(t))) :: Nil)
//   fromJson(j) = JsonCodec.expectObject(j) |> Option.map(o -> (JsonCodec.intOr("hp", 10, o), JsonCodec.stringOr("name", "none", o))) |> Option.toOk("object でない")
//   codec       = Save.make(SaveFormat.make("名前", 1), toJson, fromJson)   // 版を上げる時は |> SaveFormat.withMigration(1, 古い版の Json -> Result[String, Json])
//   起動        opened = Save.load(codec, 1)（Controls.loadDocs で読み、Res の欄へ）→ World.initial() の pending に opened#pending・opened#state が Found(v) なら v で続きから
//   保存        { pending = Save.request(値, w#pending) | w }・新しく始める時は { pending = Save.restart(w#pending) | World.initial() }
//   Main        App.addOutput(Resources.liftOutput(Save.output(codec, w -> w#pending)))
//   表示        Save.isBlocked(w#pending) が true なら「記録できません」を出す
pub mod Plugin.Save {

    use Util.Json.Json
    use fge::{DocJson, Log, SaveFormat, SaveManager, App}

    /// ゲームが渡す物。format は SaveFormat.make(...) |> withMigration(...) でゲームが作る。
    pub type alias Codec[a] = { format = SaveFormat.Format, toJson = a -> Json, fromJson = Json -> Result[String, a] }

    pub def make(format: SaveFormat.Format, toJson: a -> Json, fromJson: Json -> Result[String, a]): Codec[a] =
        { format = format, toJson = toJson, fromJson = fromJson }

    /// 起動で読んだ結果。Refused は今のゲームより新しい版（書かない）・Broken は形が違う字（控えてから書ける）・
    /// Unreadable は IO で読めなかった（理由つき。ファイルの中身が分からないので isBlocked が true で書かない）。
    pub enum Loaded[a] with Eq, ToString {
        case Missing
        case Found(a)
        case Refused(Int32)
        case Broken(String)
        case Unreadable(String)
    }

    /// load の答え。pending は World の pending の欄の初めの値に入れる。
    pub type alias Opened[a] = { state = Loaded[a], pending = Pending[a] }

    enum Gate {
        case Open
        case Keep(String, String)
        case Block
    }

    // WhyNot: record をそのまま出さない — World の型に展開されて重くなり、門と rev を外から作れてしまう。
    enum PendingData[a] {
        case PendingData({ slot = Int32, rev = Int32, gate = Gate, last = Option[a] })
    }

    /// World に持つ「保存を頼む」欄。
    pub type alias Pending[a] = PendingData[a]

    // WhyNot: 控えの字（セーブ 1 本分）や頼んだ値を出さない — World の要約・flow の表示に載ると読みにくい。
    instance ToString[PendingData[a]] {
        pub def toString(p: PendingData[a]): String = match p {
            case PendingData.PendingData(r) => "Pending(rev=${r#rev}, ${gateName(r#gate)})"
        }
    }

    def gateName(gate: Gate): String = match gate {
        case Gate.Open    => "open"
        case Gate.Keep(_, _) => "keep"
        case Gate.Block   => "block"
    }

    /// 字 ⇄ 値（純粋。実機の書きと flow の読み直しの門が同じ物を使う）。
    pub def textOf(codec: Codec[a], value: a): String =
        Util.Json.toPrettyString(2, SaveFormat.wrap((codec#toJson)(value), codec#format))

    pub def parse(codec: Codec[a], text: String): Result[String, a] =
        SaveFormat.decodeText(text, codec#format) |> Result.flatMap(json -> (codec#fromJson)(json))

    def pendingWith(slot: Int32, gate: Gate): Pending[a] =
        PendingData.PendingData({ slot = slot, rev = 0, gate = gate, last = None })

    /// まだ何も頼んでいない欄（テストと load の前だけ）。新しく始める時は今の pending を restart で持ち越す
    /// （none で作り直すと、未来の版・古い版を守る門が消えて上書きする）。
    pub def none(slot: Int32): Pending[a] = pendingWith(slot, Gate.Open)

    /// 新しく始める時に、頼み（rev と最後の値）だけ消して門は残す。
    pub def restart(pending: Pending[a]): Pending[a] = match pending {
        case PendingData.PendingData(r) => PendingData.PendingData({ rev = 0, last = None | r })
    }

    /// 起動の 1 回。ファイルが無ければ Missing・読めれば Found・未来の版は Refused・読めない字は Broken。
    /// slot はここで 1 度だけ決める（request には渡さない）。
    pub def load(codec: Codec[a], slot: Int32): Opened[a] \ Fs.FileRead =
        let path = SaveManager.slotPath(slot);
        match Fs.FileRead.read(path) {
            case Err(IoError.IoError(IoError.ErrorKind.NotFound, _)) => { state = Loaded.Missing, pending = none(slot) }
            case Err(error) => { state = Loaded.Unreadable("${path} を読めない: ${error}"), pending = pendingWith(slot, Gate.Block) }
            case Ok(text) => openText(codec, slot, path, text)
        }

    def openText(codec: Codec[a], slot: Int32, path: String, text: String): Opened[a] \ Fs.FileRead =
        match DocJson.parse(text) {
            case None => broken(slot, path, text, "JSON として読めない")
            case Some(json) =>
                let current = SaveFormat.getVersion(codec#format);
                match SaveFormat.versionOf(json, codec#format) {
                    case Some(version) if version > current =>
                        { state = Loaded.Refused(version), pending = pendingWith(slot, Gate.Block) }
                    case found => match parse(codec, text) {
                        case Err(reason) => broken(slot, path, text, reason)
                        case Ok(value) => match found {
                            case Some(version) if version < current =>
                                { state = Loaded.Found(value), pending = pendingWith(slot, keepUnlessThere(SaveFormat.backupPath(path, version), text)) }
                            case _ => { state = Loaded.Found(value), pending = none(slot) }
                        }
                    }
                }
        }

    def broken(slot: Int32, path: String, text: String, reason: String): Opened[a] \ Fs.FileRead =
        { state = Loaded.Broken(reason), pending = pendingWith(slot, keepUnlessThere("${path}.broken", text)) }

    /// 控えが既にあれば（前の起動で写した物）上書きしない。
    def keepUnlessThere(backup: String, text: String): Gate \ Fs.FileRead =
        match Fs.FileRead.read(backup) {
            case Ok(_)  => Gate.Open
            case Err(_) => Gate.Keep(backup, text)
        }

    /// 保存を頼む。未来の版を止めている間は何も変えない。
    pub def request(value: a, pending: Pending[a]): Pending[a] = match pending {
        case PendingData.PendingData(r) => match r#gate {
            case Gate.Block => pending
            case _ => PendingData.PendingData({ rev = r#rev + 1, last = Some(value) | r })
        }
    }

    /// 同じ起動の中で最後に頼んだ値（flow の読み直しの門・「つづきから」の出し分けに）。
    pub def lastRequested(pending: Pending[a]): Option[a] = match pending {
        case PendingData.PendingData(r) => r#last
    }

    /// 新しい版のセーブなどを守って書かない間は true（「記録できません」の表示に）。
    pub def isBlocked(pending: Pending[a]): Bool = match pending {
        case PendingData.PendingData(r) => match r#gate {
            case Gate.Block => true
            case _          => false
        }
    }

    /// App.addOutput へ渡す出力。頼みのたびに鍵（rev）が変わり、実機のフレームの後で 1 回書く。
    /// 跳んだ拍（起動・巻き戻し）は書かない。
    pub def output(codec: Codec[a], pendingOf: w -> Pending[a]): App.Output[w] =
        { keyOf = w -> keyOf(pendingOf(w)), write = w -> write(codec, pendingOf(w)), onJump = App.OnJump.Skip }

    def keyOf(pending: Pending[a]): String = match pending {
        case PendingData.PendingData(r) => if (r#rev == 0) "" else "${r#rev}"
    }

    // WhyNot: 起動の後に別のプロセスがファイルを書き換える場合は見ない — 起動時に読んだ字だけを控える。
    // 控えは使い切らず毎回「控え → 本体」の順に書く: 跳んだ拍で頼みが捨てられても、次の書きが控えを先に書く。
    def write(codec: Codec[a], pending: Pending[a]): Unit \ Fs.FileWrite = match pending {
        case PendingData.PendingData(r) => match r#last {
            case None => ()
            case Some(value) =>
                let backedUp = match r#gate {
                    case Gate.Keep(backup, text) => writeFile(backup, text)
                    case _                       => Ok(())
                };
                match backedUp |> Result.flatMap(_ -> writeFile(SaveManager.slotPath(r#slot), textOf(codec, value))) {
                    case Ok(_)       => ()
                    case Err(reason) => Log.warn("[Plugin.Save] 書けなかった: ${reason}")
                }
        }
    }

    def writeFile(path: String, text: String): Result[String, Unit] \ Fs.FileWrite =
        Fs.FileWrite.mkDirs("saves")
            |> Result.flatMap(_ -> Fs.FileWrite.write({ str = text }, path))
            |> Result.mapErr(error -> "${path}: ${error}")
}
