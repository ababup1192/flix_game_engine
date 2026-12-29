// 動画の音を混ぜる前に、どの WAV を読むかを決める名前の集め方。
mod VideoOut.TestVideoSounds {

    def frame(plays: List[String], sustained: List[String]): AudioMixdown.MixFrame =
        { plays = plays, sustained = sustained |> List.map(n -> { name = n, volume = 1.0, pitch = 1.0 }), mixer = AudioMixer.defaults() }

    @Test
    def testNamesCoverOneShotAndSustainedSounds(): Unit \ Assert =
        let frames = frame("shot" :: Nil, "bgm" :: Nil) :: frame("step" :: "shot" :: Nil, "bgm" :: Nil) :: Nil;
        Assert.assertEq(expected = "bgm" :: "shot" :: "step" :: Nil, VideoOut.soundNamesOf(frames) |> List.sort)

    @Test
    def testSilentFramesNeedNoSounds(): Unit \ Assert =
        Assert.assertEq(expected = Nil, VideoOut.soundNamesOf(frame(Nil, Nil) :: Nil))
}
