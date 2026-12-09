# 音（3）引き継ぎメモ
- 段①読む: 名前=target の WAV 名・looping=kind が bgm。project.json は text 差し込みで並びを保つ。
- 段②実装: go/internal/snd/sounds.go（addSounds・insertSounds・diffSounds）。run.go の cmdBuild に配線。buildResult に spec（非 JSON）を持たせた。
- 段③テスト: go/internal/snd/sounds_test.go（6 本）。
- 段④確かめ: 雛形 game-starter・3d で snd build / --check とも project.json 差 0・揃っている。bin/fge-go を worktree 内で作り直した（ignore 済み）。docs/audio.md の手順 2 を直した。
