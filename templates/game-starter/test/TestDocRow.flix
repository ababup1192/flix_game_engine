// Res.docRows の表から、読み込み・読み直し・schema の照らしが作られること。
mod TestDocRow {
    use fge::{DocTable, Resources}

    @Test
    def testToDocTableKeepsDocIdAndPathOfEveryRow(): Unit \ Assert =
        let entries: List[DocTable.Entry[Resources.With[Res.Res, World.World]]] = DocRow.toDocTable(Res.docRows());
        Assert.assertEq(expected = ("game", "assets/mygame.game.json" :: Nil) :: ("keys", "assets/player.keys.json" :: Nil)
                :: ("theme", "assets/mygame.theme.json" :: Nil) :: ("sprite", "assets/mygame.sprite.json" :: Nil)
                :: ("shader", "assets/mygame.shader.json" :: Nil) :: Nil,
            DocTable.activeDocs(entries, Resources.of(Res.defaults(), World.initial())))

    @Test
    def testFileChecksHoldOnlyTheDocSpecRows(): Unit \ Assert =
        Assert.assertEq(expected = 3, List.length(DocRow.fileChecks(Res.docRows())))
}
