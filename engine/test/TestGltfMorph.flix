mod TestGltfMorph {
    def le32(value: Int32): List[Int8] =
        List.range(0, 4) |> List.map(i -> Int32.truncateToInt8(Int32.logicalRightShift(dist = 8 * i, value)))

    // 先頭に4バイト余白。POSITION は (1, -2, 0.5)、NORMAL は (0.5, 1, -2) で異なる X を使う。
    def sample(labels: String, offset: Int32, extra: String, xBits: Int32): Vector[Int8] =
        let part = "{\"attributes\":{\"POSITION\":0,\"NORMAL\":0},\"targets\":";
        let json = "{\"asset\":{\"version\":\"2.0\"},\"nodes\":[{\"mesh\":0,\"skin\":0}]," +
            "\"meshes\":[{\"extras\":{\"targetNames\":[${labels}]},\"primitives\":[" +
            part + "[{\"POSITION\":1,\"NORMAL\":2},{\"POSITION\":0}]}," +
            part + "[{\"POSITION\":0},{\"POSITION\":1}]}]}]," +
            "\"accessors\":[" +
            "{\"bufferView\":0,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\",\"min\":[0,0,0],\"max\":[0,0,0]}," +
            "{\"bufferView\":1,\"byteOffset\":${offset},\"componentType\":5126,\"count\":1,\"type\":\"VEC3\"${extra}}," +
            "{\"bufferView\":1,\"byteOffset\":12,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\"}]," +
            "\"bufferViews\":[{\"buffer\":0,\"byteOffset\":4,\"byteLength\":12},{\"buffer\":0,\"byteOffset\":16,\"byteLength\":24}]," +
            "\"buffers\":[{\"byteLength\":40}]}";
        let data = Vector.toList(String.toBytes(json));
        let padded = List.append(data, List.repeat(Int32.remainder(4 - Int32.remainder(List.length(data), 4), 4), 32i8));
        let one = 0x3F800000;
        let minusTwo = -1073741824;
        let half = 0x3F000000;
        let bin = List.flatMap(le32, 0 :: 0 :: 0 :: 0 :: xBits :: minusTwo :: half :: half :: one :: minusTwo :: Nil);
        List.flatten(le32(0x46546C67) :: le32(2) :: le32(28 + List.length(padded) + List.length(bin)) ::
                     le32(List.length(padded)) :: le32(0x4E4F534A) :: padded ::
                     le32(List.length(bin)) :: le32(0x004E4942) :: bin :: Nil) |> List.toVector

    def names(): String = "\"blink\",\"smile\""

    /// primitive 順、名前、X 反転、法線省略時の値、ゼロ差分の省略を同じ入力で確認。
    @Test
    def testNamedTargets(): Unit \ Assert =
        let actual = GltfMorph.decode(sample(names(), 0, "", 0x3F800000)) |> Result.map(parts -> {
            let eyes = Vector.get(0, parts);
            let lips = Vector.get(1, parts);
            (Vector.length(parts), Map.size(eyes), Map.size(lips),
             Map.get("blink", eyes) |> Option.map(t -> (t#positions, t#normals)),
             Map.get("smile", lips) |> Option.map(t -> (t#positions, t#normals)))
        });
        let position = Vector#{-1.0, -2.0, 0.5};
        let blink = Some((position, Vector#{-0.5, 1.0, -2.0}));
        let smile = Some((position, Vector#{0.0, 0.0, 0.0}));
        Assert.assertEq(expected = Ok((2, 1, 1, blink, smile)), actual)

    @Test
    def testDuplicateNames(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(GltfMorph.decode(sample("\"same\",\"same\"", 0, "", 0))))

    @Test
    def testMissingName(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(GltfMorph.decode(sample("\"one\"", 0, "", 0))))

    @Test
    def testTruncatedHeader(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(GltfMorph.decode(Vector.empty())))

    @Test
    def testBadAccessorOffset(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(GltfMorph.decode(sample(names(), 2147483644, "", 0))))

    @Test
    def testSparseRejected(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(GltfMorph.decode(sample(names(), 0, ",\"sparse\":{}", 0))))

    @Test
    def testNaNRejected(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(GltfMorph.decode(sample(names(), 0, "", 0x7FC00000))))
}
