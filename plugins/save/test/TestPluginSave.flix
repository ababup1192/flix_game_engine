// Plugin.Save の規則のテスト（ゲームの Mod を引かない）。ファイルは Fs の handler で差し替える。
mod TestPluginSave {

    use Plugin.Save
    use Util.Json.Json
    use Util.Json.Json.JObject
    use fge::{DocJson, JsonCodec, LogCapture, SaveFormat}

    /// (hp, name)。record は Eq を持たないので組で持つ。
    type alias Toy = (Int32, String)

    type alias Disk = Map[String, String]

    def toy(): Toy = (7, "slime")

    def toJson(t: Toy): Json =
        JsonCodec.encodeObject(("hp", JsonCodec.encodeInt(fst(t))) :: ("name", JsonCodec.encodeString(snd(t))) :: Nil)

    def fromJson(json: Json): Result[String, Toy] =
        JsonCodec.expectObject(json)
            |> Option.map(o -> (JsonCodec.intOr("hp", 10, o), JsonCodec.stringOr("name", "none", o)))
            |> Option.toOk("object でない")

    /// 版 1 の字（name が無い）を、版 2 で name を足した形へ。
    def addName(json: Json): Result[String, Json] =
        JsonCodec.expectObject(json)
            |> Option.map(o -> JObject(Map.insert("name", JsonCodec.encodeString("migrated"), o)))
            |> Option.toOk("object でない")

    def codec(): Save.Codec[Toy] =
        Save.make(SaveFormat.make("toy", 2) |> SaveFormat.withMigration(1, addName), toJson, fromJson)

    def mainPath(): String = "saves/slot1.json"

    def v1Text(): String = "{\"format\": \"toy\", \"version\": 1, \"data\": {\"hp\": 5}}"

    def v2Empty(): String = "{\"format\": \"toy\", \"version\": 2, \"data\": {}}"

    def futureText(): String = "{\"format\": \"toy\", \"version\": 9, \"data\": {}}"

    def wrongShape(): String = "{\"format\": \"toy\", \"version\": 2, \"data\": [1]}"

    def notJson(): String = "not json {"

    /// 起動の load を、道 → 字の表の上で流す。
    def loadOn(disk: Disk): Save.Opened[Toy] =
        let found = path -> Map.get(path, disk) |> Option.toOk(IoError.IoError(IoError.ErrorKind.NotFound, path));
        run Save.load(codec(), 1) with handler Fs.FileRead {
            def read(path, k)      = k(found(path))
            def readLines(path, k) = k(found(path) |> Result.map(String.lines))
            def readBytes(path, k) = k(found(path) |> Result.map(String.toBytes))
        }

    /// どの道を読んでも PermissionDenied になる disk の上で load を流す。
    def loadDenied(): Save.Opened[Toy] =
        run Save.load(codec(), 1) with handler Fs.FileRead {
            def read(path, k)      = k(Err(denied(path)))
            def readLines(path, k) = k(Err(denied(path)))
            def readBytes(path, k) = k(Err(denied(path)))
        }

    def denied(path: String): IoError.IoError = IoError.IoError(IoError.ErrorKind.PermissionDenied, path)

    /// 書く f を流し、書こうとした (道, 字) を順に返す。denied の道は書けず Err になる（書こうとした事は残る）。
    // WhyNot: 結果を型の引数にしない — 13 個の op の handler を型ごとに作り直し、テストのコンパイルが重くなる。
    def writesOf(denied: Map[String, Result[IoError.IoError, Unit]], f: Unit -> Unit \ Fs.FileWrite): List[(String, String)] =
        region rc {
            let writes = Ref.fresh(rc, Nil);
            let ok = Ok(());
            let unsupported = path -> Err(IoError.IoError(IoError.ErrorKind.Unsupported, path));
            run f() with handler Fs.FileWrite {
                def write(data, path, k)          = { Ref.put((path, data#str) :: Ref.get(writes), writes); k(Map.getWithDefault(path, ok, denied)) }
                def writeLines(_data, path, k)    = k(unsupported(path))
                def writeBytes(_data, path, k)    = k(unsupported(path))
                def append(_data, path, k)        = k(unsupported(path))
                def appendLines(_data, path, k)   = k(unsupported(path))
                def appendBytes(_data, path, k)   = k(unsupported(path))
                def truncate(path, k)             = k(unsupported(path))
                def copyWith(_src, dst, _opts, k) = k(unsupported(dst))
                def moveWith(_src, dst, _opts, k) = k(unsupported(dst))
                def delete(path, k)               = k(unsupported(path))
                def mkDir(_path, k)               = k(ok)
                def mkDirs(_path, k)              = k(ok)
                def mkTempDir(prefix, k)          = k(Err(IoError.IoError(IoError.ErrorKind.Unsupported, prefix)))
            };
            List.reverse(Ref.get(writes))
        }

    /// pending を持つ World の代わりに pending そのものを渡して、出力を n 回書く。
    def writeTimes(n: Int32, pending: Save.Pending[Toy]): List[(String, String)] =
        writeTimesDenying(Map.empty(), n, pending)

    def writeTimesDenying(denied: Map[String, Result[IoError.IoError, Unit]], n: Int32, pending: Save.Pending[Toy]): List[(String, String)] =
        let out = Save.output(codec(), p -> p);
        writesOf(denied, () -> List.forEach(_ -> (out#write)(pending), List.range(0, n)))

    def deny(path: String): Map[String, Result[IoError.IoError, Unit]] =
        Map#{ path => Err(IoError.IoError(IoError.ErrorKind.PermissionDenied, path)) }

    def asked(opened: Save.Opened[Toy]): Save.Pending[Toy] = Save.request(toy(), opened#pending)

    def fieldOf(key: String, text: String): Option[String] =
        DocJson.parse(text) |> Option.flatMap(JsonCodec.expectObject) |> Option.map(o -> JsonCodec.stringOr(key, "", o))

    def mainWrite(): (String, String) = (mainPath(), Save.textOf(codec(), toy()))

    @Test
    def testRoundTrip(): Unit \ Assert =
        Assert.assertEq(expected = Ok(toy()), Save.parse(codec(), Save.textOf(codec(), toy())))

    @Test
    def testTextIsWrappedWithTheFormatName(): Unit \ Assert =
        Assert.assertEq(expected = Some("toy"), fieldOf("format", Save.textOf(codec(), toy())))

    @Test
    def testMissingFieldsTakeTheDefault(): Unit \ Assert =
        Assert.assertEq(expected = Ok(10), Save.parse(codec(), v2Empty()) |> Result.map(fst))

    @Test
    def testOlderVersionIsMigrated(): Unit \ Assert =
        Assert.assertEq(expected = Ok("migrated"), Save.parse(codec(), v1Text()) |> Result.map(snd))

    @Test
    def testFutureVersionIsRefusedByParse(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(Save.parse(codec(), futureText())))

    @Test
    def testTextThatIsNotJsonIsAnError(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(Save.parse(codec(), notJson())))

    @Test
    def testWrongShapeIsAnError(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(Save.parse(codec(), wrongShape())))

    @Test
    def testLoadWithoutAFileIsMissing(): Unit \ Assert =
        Assert.assertEq(expected = Save.Loaded.Missing, loadOn(Map.empty())#state)

    @Test
    def testLoadReadsTheSavedValue(): Unit \ Assert =
        Assert.assertEq(expected = Save.Loaded.Found(toy()), loadOn(Map#{ mainPath() => Save.textOf(codec(), toy()) })#state)

    @Test
    def testLoadOfAFutureVersionIsRefused(): Unit \ Assert =
        Assert.assertEq(expected = Save.Loaded.Refused(9), loadOn(Map#{ mainPath() => futureText() })#state)

    @Test
    def testLoadOfAWrongShapeIsBroken(): Unit \ Assert =
        Assert.assertEq(expected = Save.Loaded.Broken("object でない"), loadOn(Map#{ mainPath() => wrongShape() })#state)

    @Test
    def testOlderVersionWritesTheBackupBeforeTheMainFileEveryTime(): Unit \ Assert =
        Assert.assertEq(expected = ("saves/slot1.json.v1.bak", v1Text()) :: mainWrite() :: ("saves/slot1.json.v1.bak", v1Text()) :: mainWrite() :: Nil,
                        writeTimes(2, asked(loadOn(Map#{ mainPath() => v1Text() }))))

    @Test
    def testAnExistingVersionBackupIsNotWrittenAgain(): Unit \ Assert =
        Assert.assertEq(expected = mainWrite() :: Nil,
                        writeTimes(1, asked(loadOn(Map#{ mainPath() => v1Text(), "saves/slot1.json.v1.bak" => "older" }))))

    @Test
    def testABrokenTextIsKeptAsBroken(): Unit \ Assert =
        Assert.assertEq(expected = ("saves/slot1.json.broken", notJson()) :: mainWrite() :: Nil,
                        writeTimes(1, asked(loadOn(Map#{ mainPath() => notJson() }))))

    @Test
    def testAnExistingBrokenCopyIsNotWrittenAgain(): Unit \ Assert =
        Assert.assertEq(expected = mainWrite() :: Nil,
                        writeTimes(1, asked(loadOn(Map#{ mainPath() => notJson(), "saves/slot1.json.broken" => "older" }))))

    @Test
    def testARefusedLoadBlocksRequests(): Unit \ Assert =
        Assert.assertEq(expected = true, Save.isBlocked(loadOn(Map#{ mainPath() => futureText() })#pending))

    @Test
    def testARequestWhileBlockedKeepsTheKeyEmpty(): Unit \ Assert =
        let out = Save.output(codec(), p -> p);
        Assert.assertEq(expected = "", (out#keyOf)(asked(loadOn(Map#{ mainPath() => futureText() }))))

    @Test
    def testABlockedPendingWritesNothing(): Unit \ Assert =
        Assert.assertEq(expected = Nil, writeTimes(1, asked(loadOn(Map#{ mainPath() => futureText() }))))

    @Test
    def testNothingRequestedHasAnEmptyKey(): Unit \ Assert =
        Assert.assertEq(expected = "", (Save.output(codec(), p -> p)#keyOf)(Save.none(1)))

    @Test
    def testEachRequestChangesTheKey(): Unit \ Assert =
        let out = Save.output(codec(), p -> p);
        let once = Save.request(toy(), Save.none(1));
        Assert.assertEq(expected = ("1", "2"), ((out#keyOf)(once), (out#keyOf)(Save.request(toy(), once))))

    @Test
    def testLastRequestedIsTheLatestValue(): Unit \ Assert =
        Assert.assertEq(expected = Some(toy()), Save.lastRequested(Save.request(toy(), Save.none(1))))

    @Test
    def testLastRequestedIsNoneAfterLoad(): Unit \ Assert =
        Assert.assertEq(expected = None, Save.lastRequested(loadOn(Map#{ mainPath() => Save.textOf(codec(), toy()) })#pending))

    @Test
    def testWriteStoresTheRequestedValueAsText(): Unit \ Assert =
        Assert.assertEq(expected = (mainPath(), Save.textOf(codec(), toy())) :: Nil,
                        writeTimes(1, Save.request(toy(), Save.none(1))))

    @Test
    def testToStringDoesNotShowTheKeptText(): Unit \ Assert =
        Assert.assertEq(expected = "Pending(rev=0, keep)", ToString.toString(loadOn(Map#{ mainPath() => v1Text() })#pending))

    @Test
    def testAnIoErrorOnLoadIsUnreadable(): Unit \ Assert =
        Assert.assertEq(expected = Save.Loaded.Unreadable("saves/slot1.json を読めない: IoError(PermissionDenied, saves/slot1.json)"), loadDenied()#state)

    @Test
    def testAnIoErrorOnLoadBlocksWrites(): Unit \ Assert =
        Assert.assertEq(expected = true, Save.isBlocked(loadDenied()#pending))

    @Test
    def testAnIoErrorOnLoadWritesNothing(): Unit \ Assert =
        Assert.assertEq(expected = Nil, writeTimes(1, asked(loadDenied())))

    @Test
    def testTheMainFileIsNotWrittenWhenTheBackupCannotBeWritten(): Unit \ Assert + IO =
        Assert.assertEq(expected = ("saves/slot1.json.v1.bak", v1Text()) :: Nil,
                        fst(LogCapture.capture(() -> writeTimesDenying(deny("saves/slot1.json.v1.bak"), 1, asked(loadOn(Map#{ mainPath() => v1Text() }))))))

    @Test
    def testAFailedMainWriteDoesNotStopTheGame(): Unit \ Assert + IO =
        Assert.assertEq(expected = mainWrite() :: Nil,
                        fst(LogCapture.capture(() -> writeTimesDenying(deny(mainPath()), 1, Save.request(toy(), Save.none(1))))))

    @Test
    def testAFailedWriteSaysOneLine(): Unit \ Assert + IO =
        Assert.assertEq(expected = 1,
                        List.length(snd(LogCapture.capture(() -> writeTimesDenying(deny(mainPath()), 1, Save.request(toy(), Save.none(1)))))))

    @Test
    def testRestartKeepsTheBlockOfAFutureVersion(): Unit \ Assert =
        Assert.assertEq(expected = Nil, writeTimes(1, Save.request(toy(), Save.restart(loadOn(Map#{ mainPath() => futureText() })#pending))))

    @Test
    def testRestartKeepsTheBackupOfAnOlderVersion(): Unit \ Assert =
        Assert.assertEq(expected = ("saves/slot1.json.v1.bak", v1Text()) :: mainWrite() :: Nil,
                        writeTimes(1, Save.request(toy(), Save.restart(asked(loadOn(Map#{ mainPath() => v1Text() }))))))

    @Test
    def testRestartForgetsTheLastRequest(): Unit \ Assert =
        Assert.assertEq(expected = None, Save.lastRequested(Save.restart(Save.request(toy(), Save.none(1)))))

    def loadNamedOn(name: String, disk: Disk): Save.Opened[Toy] =
        let found = path -> Map.get(path, disk) |> Option.toOk(IoError.IoError(IoError.ErrorKind.NotFound, path));
        run Save.loadNamed(codec(), name) with handler Fs.FileRead {
            def read(path, k)      = k(found(path))
            def readLines(path, k) = k(found(path) |> Result.map(String.lines))
            def readBytes(path, k) = k(found(path) |> Result.map(String.toBytes))
        }

    def deletesOf(f: Unit -> Unit \ Fs.FileWrite): List[String] =
        region rc {
            let deleted = Ref.fresh(rc, Nil);
            let ok = Ok(());
            let unsupported = path -> Err(IoError.IoError(IoError.ErrorKind.Unsupported, path));
            run f() with handler Fs.FileWrite {
                def write(_data, _path, k)        = k(ok)
                def writeLines(_data, path, k)    = k(unsupported(path))
                def writeBytes(_data, path, k)    = k(unsupported(path))
                def append(_data, path, k)        = k(unsupported(path))
                def appendLines(_data, path, k)   = k(unsupported(path))
                def appendBytes(_data, path, k)   = k(unsupported(path))
                def truncate(path, k)             = k(unsupported(path))
                def copyWith(_src, dst, _opts, k) = k(unsupported(dst))
                def moveWith(_src, dst, _opts, k) = k(unsupported(dst))
                def delete(path, k)               = { Ref.put(path :: Ref.get(deleted), deleted); k(ok) }
                def mkDir(_path, k)               = k(ok)
                def mkDirs(_path, k)              = k(ok)
                def mkTempDir(prefix, k)          = k(Err(IoError.IoError(IoError.ErrorKind.Unsupported, prefix)))
            };
            List.reverse(Ref.get(deleted))
        }

    @Test
    def testNamedSaveReadsAndWritesNamedPath(): Unit \ Assert =
        let opened = loadNamedOn("system", Map#{ "saves/system.json" => Save.textOf(codec(), toy()) });
        Assert.assertEq(expected = Save.Loaded.Found(toy()), opened#state)

    @Test
    def testNamedSaveWritesToNamedPath(): Unit \ Assert =
        let p = Save.request(toy(), Save.noneNamed("system"));
        Assert.assertEq(expected = ("saves/system.json", Save.textOf(codec(), toy())) :: Nil, writeTimes(1, p))

    @Test
    def testRequestDeleteRemovesMainAndExtraPaths(): Unit \ Assert =
        let p = Save.requestDelete(Save.none(2));
        let out = Save.outputWithExtraDeletes(codec(), "saves/thumb2.png" :: Nil, x -> x);
        Assert.assertEq(expected = "saves/slot2.json" :: "saves/thumb2.png" :: Nil, deletesOf(() -> (out#write)(p)))

    @Test
    def testRequestDeleteIsBlockedForFutureVersion(): Unit \ Assert =
        let p = Save.requestDelete(loadOn(Map#{ mainPath() => futureText() })#pending);
        let out = Save.output(codec(), x -> x);
        Assert.assertEq(expected = Nil, deletesOf(() -> (out#write)(p)))

    @Test
    def testRequestDeleteClearsLastRequested(): Unit \ Assert =
        let p = Save.requestDelete(Save.request(toy(), Save.none(1)));
        Assert.assertEq(expected = None, Save.lastRequested(p))
}
