package toolfind

import (
	"errors"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func host(goos string, env map[string]string, path map[string]string, files ...string) Host {
	has := map[string]bool{}
	for _, f := range files {
		has[f] = true
	}
	return Host{GOOS: goos, Getenv: func(k string) string { return env[k] },
		LookPath: func(n string) (string, error) {
			if p := path[n]; p != "" {
				return p, nil
			}
			return "", errors.New("無い")
		},
		Glob: func(pattern string) ([]string, error) {
			var out []string
			for _, f := range files {
				if ok, _ := filepath.Match(pattern, f); ok {
					out = append(out, f)
				}
			}
			return out, nil
		},
		IsFile: func(p string) bool { return has[p] },
		Runs:   func(argv []string) bool { return !strings.Contains(argv[0], "WindowsApps") },
		FFmpeg: func(string, string) (string, error) { return filepath.Join("bin", "ffmpeg"), nil }}
}

func TestBlenderOnEachOS(t *testing.T) {
	win := func(v string) string {
		return filepath.Join("PF", "Blender Foundation", "Blender "+v, "blender.exe")
	}
	for name, c := range map[string]struct {
		h    Host
		want string
	}{
		"macOS":    {host("darwin", nil, nil, "/Applications/Blender.app/Contents/MacOS/Blender"), "/Applications/Blender.app/Contents/MacOS/Blender"},
		"Windows":  {host("windows", map[string]string{"ProgramFiles": "PF"}, nil, win("4.5"), win("5.2")), win("5.2")},
		"Linux":    {host("linux", nil, nil, "/snap/bin/blender"), "/snap/bin/blender"},
		"PATH が先":  {host("linux", nil, map[string]string{"blender": "/x/blender"}, "/snap/bin/blender"), "/x/blender"},
		"環境変数が一番先": {host("linux", map[string]string{"FGE_BLENDER": "/my/b"}, map[string]string{"blender": "/x/blender"}, "/my/b"), "/my/b"},
	} {
		got, err := c.h.Find("blender", "", "")
		if err != nil || !reflect.DeepEqual(got, []string{c.want}) {
			t.Errorf("%s: %v %v", name, got, err)
		}
	}
}

func TestWindowsPythonSkipsTheStoreStub(t *testing.T) {
	stub := `C:\WindowsApps\python3.exe`
	h := host("windows", nil, map[string]string{"python3": stub, "py": `C:\Windows\py.exe`})
	if got, err := h.Find("python3", "", ""); err != nil || !reflect.DeepEqual(got, []string{`C:\Windows\py.exe`, "-3"}) {
		t.Fatalf("%v %v", got, err)
	}
	h = host("windows", nil, map[string]string{"python3": stub})
	if _, err := h.Find("python3", "", ""); err == nil {
		t.Fatal("Store の偽物を受けた")
	}
}

func TestFfprobeComesFromTheSameFolderAsFfmpeg(t *testing.T) {
	beside := filepath.Join("bin", "ffprobe")
	h := host("linux", nil, map[string]string{"ffprobe": "/other/ffprobe"}, beside)
	if got, err := h.Find("ffprobe", "", ""); err != nil || got[0] != beside {
		t.Fatalf("%v %v", got, err)
	}
}
