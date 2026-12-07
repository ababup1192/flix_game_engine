// 描き出しの場面の表。
mod TestShots {
    /// 場面の名前は重ならない（重なると後ろの場面が引けない）。
    @Test
    def testNamesAreUnique(): Unit \ Assert =
        Assert.assertEq(expected = List.length(Shots.names()), List.length(List.distinct(Shots.names())))

    /// 表紙の場面（title）は必ずある。
    @Test
    def testHasTitle(): Unit \ Assert =
        Assert.assertTrue(List.memberOf("title", Shots.names()))
}
