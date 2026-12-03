### 時刻表・時計・音
summary: 時刻表（Timeline）・時計・拍と小節・音（Sfx・Loop・外の素材）
keywords: Timeline, addClock, ポーズ, ヒットストップ, 拍, Sfx, Loop, audioSeconds, snd
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 演出の時刻表を書く・描く・鳴らす | `Timeline.build`+`withSound` → `soundsBetween`（時計は `soundsOnClock`）→ `App.withAudio` |
| 演出の待ちが先の拍で変わる（全部が済んでから始める・置き直さない） | `Timeline.afterAll`（基準ごとに間）→ `Timeline.build` |
| 演出をスキップで飛ばす・読み終えを待つ・続きを後から足す（音は飛ばし、命令は飛ばした所の物も当てる） | `Timeline.PlaybackLog`（`resumeOn` / `skipToNextWait`）→ `playheadOn`・`soundsOnWall`・`startedOnWall`。表は毎フレーム組み直し、変えるのは後ろへ足すのと今より後ろを縮めるだけ |
| ポーズ・ヒットストップで止める・遅くする（遊びと実時間を分ける） | `App.addClock` + `Clock.Pace`・`frame#realNow` |
| 規則の奥の出来事で鳴らす（固定刻みでも 1 回） | `Emit.emit` → `Emit.collectInto` で World に溜め `Emit.since` |
| 曲の拍・小節に乗せる | `Duration.Bars` / `ToNextBar` / `ToPickup` + `Timeline.tempo` |
| 演出の長さ・待ち・溜めの目安 | engine の `docs/pacing.md` |
| 音の名前を型で止める（一発と鳴り続ける音を取り違えない） | `Sfx[s]` / `Loop[s]` + `Sfx.collect` / `Loop.collect` |
| 曲の頭を 1 回だけ鳴らし本編をループ | `SfxSynth.renderLooped` + `App.withSustained` |
| 音の長さ（秒）をゲームで使う（効果音が鳴り終わるまで次へ進まない） | `GameEngine.Audio.audioSeconds(name)`（描く元を組む所からも呼べる・ブラウザ版では音が Fs の表に無いので WAV を `Fs.FileRead.readBytes` で読む形は必ず失敗する・engine の `docs/audio.md` の「音の長さをゲームのコードで使う」） |
| 効果音・曲を作る・直す（音割れも検査） | 台本 `*.snd.star` か `*.sndsrc.json` を `bin/fge snd build` |
| ゲームの BGM・効果音を外のフリー素材から選ぶ（ジャンル別の候補・規約・クレジットの書き所） | engine の `docs/audio.md` の「外から持ってくる BGM・効果音」（クレジット必須の素材と相談の要る素材がある・クレジットは `CREDITS.md` とゲームの中） |
