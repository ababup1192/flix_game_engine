
## 段 1（snd-example 1〜3・A 担当）
- example.go・examples/sound.snd.star・run.go（case example と usage）・cmd_snd.go・mus.go partOf（和音の list の文）・check.go seam の fix の文・example_test.go・snd_mus_test.go を足した。
- `go test ./internal/snd/` ok。見本は gate 0・lint 0 で WAV 3 本を書く。

## 段 1〜2（starter-sound・2D）
- game-starter: art/sound.snd.star（見本と同じ）・atelier/ の WAV 3 本（score 100）・project.json sounds（sfx は looping:false が必須: 無いと render が読めない）・src/Sound.flix・Game.app に withAudio（ws#before#world）と withSustained（Resources.read）・test/TestSound.flix 5 本（App.trace で配線も確認）。
- 2D: bin/fge check OK・test 28 件 pass・reference 4 枚バイト一致（差 0）。

## 段 3〜6（A 担当）
- 3D: 2D と同じ Sound.flix・TestSound（3D は World.begin(res, w)・HeadlessLoad 経由）・Game.app 2 行・project.json。check OK・test 29 件 pass。
- go: example_test.go に TestStartersMatchExample（台本バイト一致・WAV ±1）・gates.json goReads に 1 行。snd・gates・testselect・agentdocs ok。
- 案内: time-audio.md の 2 行を 3 行へ・README に「音」の節（両スターター）。
- 注意: doclookup の TestRecallTune272 は、変更前の HEAD でも同じ値（上位1 46.4% < 床 46.8）で落ちる（私の変更とは無関係）。
- 3D の reference 比較は render-all が重く待ち中。
