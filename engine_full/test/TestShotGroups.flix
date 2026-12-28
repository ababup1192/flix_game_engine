// TestShotGroups — 描き出す場面の組: 並びのまま分ける・同時に組んでも名前の並びで返る・途中の例外は待ち続けずに場面の名前つきで返る。
mod TestShotGroups {
    import java.lang.{IllegalStateException, Thread}

    def failedShot(result: Result[ShotOut.Internal.Failure, List[(String, Int32)]]): Option[String] = match result {
        case Err(failure) => Some(failure#shot)
        case Ok(_)        => None
    }

    @Test
    def testGroupsKeepTheOrder(): Unit \ Assert =
        Assert.assertEq(expected = ("a" :: "b" :: Nil) :: ("c" :: Nil) :: Nil, ShotOut.Internal.groupsOf("a" :: "b" :: "c" :: Nil))

    @Test
    def testSlowFirstShotStaysFirst(): Unit \ {Assert, IO} =
        let build = name -> { if (name == "slow") Thread.sleep(50i64) else (); String.length(name) };
        Assert.assertEq(expected = Some(("slow", 4) :: ("b", 1) :: Nil), ShotOut.Internal.buildTogether(build, "slow" :: "b" :: Nil) |> Result.toOption)

    @Test
    def testExceptionReturnsTheShotName(): Unit \ {Assert, IO} =
        let build = name -> if (name == "broken") throw new IllegalStateException("鍵が無い") else 1;
        Assert.assertEq(expected = Some("broken"), failedShot(ShotOut.Internal.buildTogether(build, "good" :: "broken" :: Nil)))

    @Test
    def testTwoExceptionsReturnTheFirstName(): Unit \ {Assert, IO} =
        let build = (name: String) -> { if (name == "slow") Thread.sleep(50i64) else (); if (String.length(name) > 0) throw new IllegalStateException(name) else 1 };
        Assert.assertEq(expected = Some("slow"), failedShot(ShotOut.Internal.buildTogether(build, "slow" :: "fast" :: Nil)))

    @Test
    def testNoShotsMakeNoGroups(): Unit \ Assert =
        Assert.assertEq(expected = Nil, ShotOut.Internal.groupsOf(Nil))
}
