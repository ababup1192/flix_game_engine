package snd

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// 見本は検査の閾値が変わっても gate 0・lint 0 で通る（見本を build して確かめる）。
func TestExampleBuildsClean(t *testing.T) {
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, "art"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "art", "sound.snd.star"), []byte(exampleScript), 0o644); err != nil {
		t.Fatal(err)
	}
	var out, errOut strings.Builder
	if code := cmdBuild(&out, &errOut, engineRoot, dir, []string{"art/sound.snd.star"}, true); code != 0 {
		t.Fatalf("見本が通らない（終了コード %d）\n%s\n%s", code, out.String(), errOut.String())
	}
	for _, w := range []string{"sfx/se_blip.wav", "sfx/se_ok.wav", "bgm/bgm_field.wav"} {
		if _, err := os.Stat(filepath.Join(dir, "atelier", w)); err != nil {
			t.Errorf("WAV が書かれていない: %s", w)
		}
	}
}

// 2 つのスターターの art/・atelier/ は見本とそろっている（台本はバイトで同じ・WAV は長さが同じでサンプルの差が ±1 以下）。
// ±1 は arm64 だけが積和を 1 命令にまとめ、16bit の丸めが 1 ずれうるため。
func TestStartersMatchExample(t *testing.T) {
	built := t.TempDir()
	if err := os.MkdirAll(filepath.Join(built, "art"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(built, "art", "sound.snd.star"), []byte(exampleScript), 0o644); err != nil {
		t.Fatal(err)
	}
	var out, errOut strings.Builder
	if code := cmdBuild(&out, &errOut, engineRoot, built, []string{"art/sound.snd.star"}, true); code != 0 {
		t.Fatalf("見本が通らない（終了コード %d）\n%s", code, errOut.String())
	}
	for _, starter := range []string{"game-starter", "game-starter-3d"} {
		root := filepath.Join(engineRoot, "templates", starter)
		got, err := os.ReadFile(filepath.Join(root, "art", "sound.snd.star"))
		if err != nil || string(got) != exampleScript {
			t.Errorf("%s: art/sound.snd.star が見本と違う（bin/fge snd example > art/sound.snd.star の後に snd build）: %v", starter, err)
		}
		for _, w := range []string{"sfx/se_blip.wav", "sfx/se_ok.wav", "bgm/bgm_field.wav"} {
			wantClip := readClip(t, filepath.Join(built, "atelier", w))
			gotClip := readClip(t, filepath.Join(root, "atelier", w))
			if len(wantClip.Ints) != len(gotClip.Ints) {
				t.Errorf("%s/%s: 長さが違う %d ≠ %d（snd build をやり直す）", starter, w, len(gotClip.Ints), len(wantClip.Ints))
				continue
			}
			for i := range wantClip.Ints {
				if d := int(wantClip.Ints[i]) - int(gotClip.Ints[i]); d > 1 || d < -1 {
					t.Errorf("%s/%s: サンプル %d が %d 違う（snd build をやり直す）", starter, w, i, d)
					break
				}
			}
		}
	}
}

func readClip(t *testing.T, path string) Clip {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	c, err := DecodeWAV(data)
	if err != nil {
		t.Fatalf("%s: %v", path, err)
	}
	return c
}

func TestExampleIsWhatRunPrints(t *testing.T) {
	var out, errOut strings.Builder
	if code := Run(&out, &errOut, engineRoot, ".", []string{"example"}, false); code != 0 || out.String() != exampleScript {
		t.Fatalf("example は台本をそのまま出して 0: code=%d", code)
	}
}
