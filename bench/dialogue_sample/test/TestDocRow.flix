// Res.docRows の表から、読み込み・読み直し・schema の照らしが作られること。
mod TestDocRow {
    use fge::{DocTable, Resources}

    @Test
    def testToDocTableKeepsDocIdAndPathOfEveryRow(): Unit \ Assert =
        let entries: List[DocTable.Entry[Resources.With[Res.Res, World.World]]] = DocRow.toDocTable(Res.docRows());
        Assert.assertEq(expected = ("game", "assets/dialogue_sample.game.json" :: Nil) :: ("keys", "assets/player.keys.json" :: Nil)
                :: ("theme", "assets/dialogue_sample.theme.json" :: Nil) :: ("sprite", "assets/dialogue_sample.sprite.json" :: Nil)
                :: ("shader", "assets/dialogue_sample.shader.json" :: Nil)
                :: ("figure", "assets/dialogue_sample.figure.shader.json" :: Nil) :: ("elder", "assets/dialogue_sample.elder.shader.json" :: Nil) :: ("clerk", "assets/dialogue_sample.clerk.shader.json" :: Nil) :: ("traveler", "assets/dialogue_sample.traveler.shader.json" :: Nil) :: ("dialogue", "assets/talk/dialogue.json" :: Nil) :: Nil,
            DocTable.activeDocs(entries, Resources.of(Res.defaults(), World.initial())))

    @Test
    def testFileChecksHoldOnlyTheDocSpecRows(): Unit \ Assert =
        Assert.assertEq(expected = 3, List.length(DocRow.fileChecks(Res.docRows())))
}
