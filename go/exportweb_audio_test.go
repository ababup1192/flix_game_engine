package main

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/snd"
	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

func TestWebLicensedAudio(t *testing.T) {
	game := t.TempDir()
	t.Setenv("FGE_HOME", t.TempDir())
	raw, err := soundbank.Sample("wood01")
	if err != nil {
		t.Fatal(err)
	}
	write := func(p string, data []byte) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(p), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, data, 0600); err != nil {
			t.Fatal(err)
		}
	}
	src := filepath.Join(t.TempDir(), "private.wav")
	write(src, raw)
	run := func(args ...string) {
		t.Helper()
		var out, errs strings.Builder
		if snd.Run(&out, &errs, "..", game, args, false) != 0 {
			t.Fatal(out.String(), errs.String())
		}
	}
	run("library", "add", "hit", src, "--allow-web")
	var sounds []webSound
	for _, name := range []string{"one", "two", "later", "unused"} {
		rel := "build/licensed-audio/" + name + ".wav"
		write(filepath.Join(game, name+".sndsrc.json"), []byte(`{"target":"`+rel+`","voices":[{"ops":[{"external":{"id":"hit","ms":300,"speed":0.9}}]}],"post":[{"finish":{}},{"normalize":{}}]}`))
		run("build", name+".sndsrc.json")
		if name != "unused" {
			sounds = append(sounds, webSound{Name: name, Path: rel})
		}
	}
	sounds = append(sounds, webSound{Name: "alias", Path: sounds[0].Path}, webSound{Name: "normal", Path: "normal.wav"})
	write(filepath.Join(game, "normal.wav"), raw)
	for _, mode := range []string{"wav", "mock", "ffmpeg"} {
		t.Run(mode, func(t *testing.T) {
			var enc webEncoders
			if mode == "mock" {
				enc.FFmpeg = fakeToolSized(t, 100)
			}
			if mode == "ffmpeg" {
				p, e := exec.LookPath("ffmpeg")
				if e != nil {
					t.Skip("ffmpeg")
				}
				enc.FFmpeg = p
			}
			b, e := buildWebBundle(game, "demo", exportProject{Sounds: sounds}, false)
			if e != nil {
				t.Fatal(e)
			}
			out := t.TempDir()
			write(exportAssetPath(out, "normal.wav"), raw)
			r, e := transcodeAndPackAudio(game, out, &b, nil, defaultWebCompress(), enc, map[string]bool{sounds[2].Path: true})
			if e != nil {
				t.Fatal(e)
			}
			a := b.AudioPacks[sounds[0].Path]
			if len(b.AudioPacks) != 3 || a.Offset != 8 || b.AudioPacks[sounds[1].Path].Offset != 8+a.Length || b.served(sounds[2].Path) != "audio-1.pack" || !fileExists(exportAssetPath(out, "normal.wav")) {
				t.Fatal(b.AudioPacks)
			}
			if mode != "wav" && a.Fallback == nil {
				t.Fatal(r.Notes)
			}
			if mode == "ffmpeg" {
				data, e := os.ReadFile(exportAssetPath(out, a.Path))
				if e != nil {
					t.Fatal(e)
				}
				cmd := exec.Command(enc.FFmpeg, "-v", "error", "-i", "pipe:0", "-f", "null", "-")
				cmd.Stdin = bytes.NewReader(data[a.Offset : a.Offset+a.Length])
				if msg, e := cmd.CombinedOutput(); e != nil {
					t.Fatal(e, string(msg))
				}
			}
			if a.Fallback != nil {
				a = *a.Fallback
			}
			data, e := os.ReadFile(exportAssetPath(out, a.Path))
			if e != nil {
				t.Fatal(e)
			}
			processed, e := os.ReadFile(filepath.Join(game, sounds[0].Path))
			if e != nil || !bytes.Equal(processed, data[a.Offset:a.Offset+a.Length]) || bytes.Contains(data, raw) {
				t.Fatal("加工済み WAV が一致しません")
			}
			write(exportAssetPath(out, a.Path), data[:len(data)-1])
			if validateAudioPacks(out, &b) == nil {
				t.Fatal("破損を見逃しました")
			}
		})
	}
	run("library", "remove", "hit")
	if _, e := buildWebBundle(game, "demo", exportProject{Sounds: sounds}, false); e == nil {
		t.Fatal("解除後に出力できました")
	}
}

func TestWebAudioSourceLink(t *testing.T) {
	game := t.TempDir()
	src := filepath.Join(t.TempDir(), "private.wav")
	if err := os.WriteFile(src, []byte("private"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(src, filepath.Join(game, "normal.wav")); err != nil {
		t.Skip(err)
	}
	if _, err := buildWebBundle(game, "demo", exportProject{Sounds: []webSound{{Path: "normal.wav"}}}, false); err == nil {
		t.Fatal("ゲーム外の原音を公開できました")
	}
}
