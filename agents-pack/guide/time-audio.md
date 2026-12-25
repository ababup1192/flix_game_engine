### 時刻表・時計・音
summary: 時刻表（Timeline）・時計・拍と小節・音（Sfx・Loop・外の素材）
keywords: BGM, 曲, 作曲, 音楽, Timeline, TimeScale, SceneSeq, 攻撃演出, 命中音, ダメージ表示, addClock, ポーズ, ヒットストップ, 拍, Sfx, Loop, audioSeconds, snd, ばね, Spring, 追従, なめらか
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 動く目標をなめらかに追う（3D カメラ・狙い・遅れて揺れる物。2D カメラの追従は `CameraRig`） | 状態を World に持ち毎コマ `Spring.step(Spring.critical(半分に近づく秒), dt, 目標, s)`・3D は `step3`・角は `stepAngle`・揺らすなら `Spring.fromFrequency(回/秒, 0.3)` |
| 演出の時刻表を書く・アニメーションと効果音を同期する | `Timeline.build`+`withSound` → `soundsOn`（時計のあるゲームは `soundsOnClock`）→ `App.withAudio` |
| 攻撃演出・攻撃モーション・被弾・命中音・ダメージ表示を同期する | `Timeline.withSound(name, step)` で音を付け、表示は `progressOf`、音は `Timeline.soundsOn(Timeline.Playback.Play, prev, now, tl)`。前後の秒を `playheadAt` で変換 |
| 命中・回収などのタイミングで状態を1回だけ更新する | 更新側で `Timeline.eventsOn(Timeline.Playback.Play, prev, now, tl)` のタグを順に処理。描画は `stateOf`・`progressOf`、SE は `soundsOn` に同じ再生位置を渡す。開始時だけ `Enter`、シークは `Seek` |
| 同時再生・連続入力で複数の演出が重なる | 開始時刻を演出ごとに持ち、最後の区間の SE を処理してから `Timeline.endOf` で終了を判定する。カットを順番に進める場合は `SceneSeq.tick` |
| 固定更新中に終了した短い演出の SE が抜ける | 更新ごとに `Timeline.soundsOn` で音を拾ってから演出を削除。開始時刻の音は初回だけ `Playback.Enter`。更新側の `Emit.collectInto` で集め、音声側で `Emit.since` を読む |
| ポーズだけヒットストップして入力を受け続ける | `TimeScale.gameAt` を描画用の経過時間に適用する。完全に固定する区間では同じ姿勢を返す |
| 演出の待ちが先の拍で変わる（全部済んでから始める） | `Timeline.afterAll`（基準ごとに間）→ `Timeline.build` |
| 演出をスキップ・読み終えを待つ・続きを後から足す | `Timeline.PlaybackLog`（`resumeOn` / `skipToNextWait`）→ `playheadOn`・`soundsOnWall`・`startedOnWall` |
| 時刻表を途中で変える | 毎コマ組み直す・変えるのは後ろへ足すのと今より後ろを縮めるだけ |
| ポーズ・ヒットストップ（遊びと実時間を分ける） | `App.addClock` + `Clock.Pace`・`frame#realNow` |
| イベントで効果音を鳴らす・固定更新で音が抜ける | `Emit.emit` → `Emit.collectInto` → `Emit.since` |
| 曲の拍・小節に乗せる | `Duration.Bars` / `ToNextBar` / `ToPickup` + `Timeline.tempo` |
| 演出の長さ・待ち・溜めの目安 | engine の `docs/pacing.md` |
| 音の名前を型で止める（一発と鳴り続ける音） | `Sfx[s]` / `Loop[s]` + `Sfx.collect` / `Loop.collect` |
| 曲の頭を 1 回だけ鳴らし本編をループ | `SfxSynth.renderLooped` + `App.withSustained` |
| 音の長さ（秒）を使う | `GameEngine.Audio.audioSeconds(name)`（WAV を `Fs.FileRead.readBytes` で読まない） |
| 効果音を作る・直す（音割れも検査） | スターターなら `art/sound.snd.star` に `sfx(...)` を 1 行足して `bin/fge snd build art/sound.snd.star`。無ければ `bin/fge snd example > art/sound.snd.star`（調え済みの見本）。個別の `*.sndsrc.json` も `snd build` |
| BGM をこのゲームのために作る（必須・手順） | engine の `docs/audio.md`「BGM はゲームごとに作る」。場面ごとのイメージを決める → 作曲 → `sounds` に `"looping": true` で登録 → `Sound.sustainOf` で鳴らす → `bin/fge bgm plan 曲名="使う場面とイメージ"` → `bin/fge bgm check`。テンプレートや見本の曲は使わない |
| 曲（BGM）を台本で書く | `mus.chords`・`mus.mml`・`mus.bass`・`mus.arp` → `snd.write_chip` → `op.song`。関数と譜面の形は `bin/fge snd ops --md` の末尾。`"style": "neo"` なら響き・ノコギリ・FM も使える |
| 場面や時間帯で曲の雰囲気を変える（途切れさせない） | 同じ速さ・同じ長さの編曲を何本か作り、`App.withSustained` で全部を鳴らし続けて `volume` だけ混ぜる |
| 作った音を鳴らす（作る → 置く → 登録 → 鳴らす） | `snd build` が `atelier/…wav` を書く → project.json の `sounds` に name・path・looping を手で書く（曲は `"looping": true`）→ スターターなら効果音は `Sound.Se` と `cuesOf`、曲は `Sound.sustainOf` に 1 行（配線は `Game.app` に済み）。録音素材は `assets/` に置いて同じく手で `sounds` へ |
| 人が指定した時だけ、BGM・効果音を外のフリー素材から選ぶ（規約） | engine の `docs/audio.md`「外から持ってくる BGM・効果音」（クレジットは `CREDITS.md` とゲームの中） |
