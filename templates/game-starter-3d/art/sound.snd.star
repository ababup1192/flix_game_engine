# 効果音 2 つの見本（bin/fge snd example が出す。検査は gate 0・lint 0）。
# WhyNot: 曲の見本は置かない。置くと、どのゲームも同じ曲になる。曲はゲームごとに作る（bin/fge guide BGM）。
# 音を足す時は:
#   1. main() に 1 行足す（効果音は sfx(...)）
#   2. bin/fge snd build art/sound.snd.star で atelier/ へ WAV を書く（score と直し方が出る）
#   3. 足した音を project.json の sounds に書き、ゲームの Sound.Se に名前を足す
# 曲の罠: 小節の数は len(p)（mus.bars は part を取り、和音の並びは取らない）・旋律の最後の小節を休みで終えない（継ぎ目の gate に掛かる）。

def sfx(name, voices):
    snd.write_spec("//art/sfx/%s.sndsrc.json" % name, {
        "version": 1, "target": "//atelier/sfx/%s.wav" % name, "kind": "sfx",
        "style": "free", "channels": "mono", "voices": voices,
        "post": [op.finish(in_ms = 2, out_ms = 12), op.normalize(lufs = -20)],
    })

def tone(hz, ms, at = 0, amp = 0.3, duty = 0.5, decay = 40, to_hz = None):
    return {"at": at, "ops": [op.pulse(hz = hz, ms = ms, amp = amp, duty = duty, to_hz = to_hz, accumulate = to_hz != None),
                              op.lowpass(hz = hz * 3, stages = 2), op.env(attack_ms = 2, decay_ms = decay)]}

def main():
    sfx("se_blip", [tone(880, 30, decay = 20)])                       # 会話の 1 文字
    sfx("se_ok", [tone(660, 60), tone(990, 90, at = 60)])            # 決める
main()
