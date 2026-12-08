# 効果音 2 つと曲 1 本の見本（bin/fge snd example が出す。検査は gate 0・lint 0）。
# 音を足す時は:
#   1. main() に 1 行足す（効果音は sfx(...)・曲は bgm(...)）
#   2. bin/fge snd build art/sound.snd.star で atelier/ へ WAV を書く（score と直し方が出る）
#   3. 足した音を project.json の sounds に書き、ゲームの Sound.Se / Sound.Bgm に名前を足す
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

INSTRUMENTS = {
    "lead": {"duty": "50", "vol": "12 11 10 | 9 / 6 3 1 0"},
    "pluck": {"duty": "12", "vol": "8 6 4 3 2 1 0"},
    "tri": {"vol": "15 | 15 / 0"},
    "kick": {"duty": "long", "vol": "15 11 7 3 0"},
    "hat": {"duty": "short", "vol": "6 3 0"},
}

def bgm(name, bpm, chords, melody):
    p = mus.chords(chords)  # 和音の並び。小節の数は len(p)
    chip = snd.write_chip("//art/bgm/%s.chip.json" % name, {
        "bpm": bpm, "gain": 0.4, "instruments": INSTRUMENTS,
        "channels": [{"name": "pulse1", "part": "pulse", "vol": 0.55}, {"name": "pulse2", "part": "pulse", "vol": 0.3},
                     {"name": "triangle", "part": "triangle", "vol": 0.6}, {"name": "noise", "part": "noise", "vol": 0.25}],
        "body": {"pulse1": mus.mml(melody, inst = "lead"),
                 "pulse2": mus.arp(p, [0, 1, 2, 1], "x.x.x.x.x.x.x.x.", inst = "pluck"),
                 "triangle": mus.bass(p, "x---x---x---x---", ["1", "5"], inst = "tri"),
                 "noise": mus.drums({"kick": "x.......x.......", "hat": "..x...x...x...x."}, {"kick": "C-3 kick", "hat": "C-7 hat"}) * len(p)},
    })
    snd.write_spec("//art/bgm/%s.sndsrc.json" % name, {
        "version": 1, "target": "//atelier/bgm/%s.wav" % name, "kind": "bgm", "style": "free", "channels": "mono",
        "voices": [{"ops": [op.song(chip = chip)]}], "post": [op.normalize(lufs = -16)],
    })

def main():
    sfx("se_blip", [tone(880, 30, decay = 20)])                       # 会話の 1 文字
    sfx("se_ok", [tone(660, 60), tone(990, 90, at = 60)])            # 決める
    bgm("bgm_field", 104, "C | Am | F | G", "o5 e4 g4 a4 g4 | e2 c4 d4 | f4 a4 g4 f4 | d4 e4 f4 g4")
main()
