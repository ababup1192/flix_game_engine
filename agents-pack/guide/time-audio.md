### 時刻表・時計・音
summary: 時刻表（Timeline）・時計・拍と小節・音（Sfx・Loop・外の素材）
keywords: Timeline, addClock, ポーズ, ヒットストップ, 拍, Sfx, Loop, audioSeconds, snd
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 演出の時刻表を書く・鳴らす | `Timeline.build`+`withSound` → `soundsOn`（時計のあるゲームは `soundsOnClock`）→ `App.withAudio` |
| 演出の待ちが先の拍で変わる（全部済んでから始める） | `Timeline.afterAll`（基準ごとに間）→ `Timeline.build` |
| 演出をスキップ・読み終えを待つ・続きを後から足す | `Timeline.PlaybackLog`（`resumeOn` / `skipToNextWait`）→ `playheadOn`・`soundsOnWall`・`startedOnWall` |
| 時刻表を途中で変える | 毎コマ組み直す・変えるのは後ろへ足すのと今より後ろを縮めるだけ |
| ポーズ・ヒットストップ（遊びと実時間を分ける） | `App.addClock` + `Clock.Pace`・`frame#realNow` |
| 規則の奥の出来事で鳴らす | `Emit.emit` → `Emit.collectInto` → `Emit.since` |
| 曲の拍・小節に乗せる | `Duration.Bars` / `ToNextBar` / `ToPickup` + `Timeline.tempo` |
| 演出の長さ・待ち・溜めの目安 | engine の `docs/pacing.md` |
| 音の名前を型で止める（一発と鳴り続ける音） | `Sfx[s]` / `Loop[s]` + `Sfx.collect` / `Loop.collect` |
| 曲の頭を 1 回だけ鳴らし本編をループ | `SfxSynth.renderLooped` + `App.withSustained` |
| 音の長さ（秒）を使う | `GameEngine.Audio.audioSeconds(name)`（WAV を `Fs.FileRead.readBytes` で読まない） |
| 効果音・曲を作る・直す（音割れも検査） | 台本 `*.snd.star` か `*.sndsrc.json` を `bin/fge snd build` |
| 作った音を鳴らす（作る → 置く → 登録 → 鳴らす） | `snd build` が `atelier/…wav` を書く → project.json の `sounds` に name と path（`atelier/…wav` のまま）を手で書く → `App.withAudio`。録音素材は `assets/` に置いて同じく手で `sounds` へ |
| BGM・効果音を外のフリー素材から選ぶ（規約） | engine の `docs/audio.md`「外から持ってくる BGM・効果音」（クレジットは `CREDITS.md` とゲームの中） |
