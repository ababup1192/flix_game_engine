package testkey

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// fakeEnv は全部取れる材料。overrides のキー（「名前 引数…」）の出力で差し替える。
func fakeEnv(overrides map[string]string) Env {
	base := map[string]string{
		"git rev-parse HEAD:go":              "abc\n",
		"git status --porcelain -- go":       "",
		"/chrome --version":                  "Chrome 1\n",
		"ffmpeg -version":                    "ffmpeg 7\nmore\n",
		"ffprobe -version":                   "ffprobe 7\n",
		"/cwebp -version":                    "1.4\n",
		"/dwebp -version":                    "1.4\n",
		"git --version":                      "git 2\n",
		"make --version":                     "GNU Make 4\n",
		"sw_vers -productVersion":            "15\n",
		"sysctl -n machdep.cpu.brand_string": "M3\n",
	}
	for k, v := range overrides {
		base[k] = v
	}
	return Env{
		Root: "/r",
		Run: func(_ string, name string, args ...string) (string, error) {
			out, ok := base[strings.Join(append([]string{name}, args...), " ")]
			if !ok {
				return "", errors.New("無い")
			}
			return out, nil
		},
		Getenv: func(string) string { return "" },
		Chrome: func() (string, error) { return "/chrome", nil },
		Web:    func(n string) string { return "/" + n },
	}
}

func TestSameMaterialsGiveSameKey(t *testing.T) {
	a, errA := Compute(fakeEnv(nil))
	b, errB := Compute(fakeEnv(nil))
	if errA != nil || errB != nil || a != b {
		t.Fatalf("a=%q(%v) b=%q(%v)", a, errA, b, errB)
	}
}

func TestKeyChangesWhenInputChanges(t *testing.T) {
	base, _ := Compute(fakeEnv(nil))
	for name, o := range map[string]map[string]string{
		"go の木":     {"git rev-parse HEAD:go": "def\n"},
		"Chrome の版": {"/chrome --version": "Chrome 2\n"},
		"ffmpeg の版": {"ffmpeg -version": "ffmpeg 8\n"},
		"cwebp の版":  {"/cwebp -version": "1.5\n"},
		"macOS":     {"sw_vers -productVersion": "16\n"},
	} {
		got, err := Compute(fakeEnv(o))
		if err != nil || got == base {
			t.Errorf("%s: key=%q err=%v", name, got, err)
		}
	}
}

func TestEnvValueChangesKey(t *testing.T) {
	e := fakeEnv(nil)
	base, _ := Compute(e)
	e.Getenv = func(n string) string {
		if n == "FGE_CHROME" {
			return "/other"
		}
		return ""
	}
	got, err := Compute(e)
	if err != nil || got == base {
		t.Fatalf("key=%q err=%v", got, err)
	}
}

func TestNoKeyWhenGoIsDirty(t *testing.T) {
	if _, err := Compute(fakeEnv(map[string]string{"git status --porcelain -- go": " M go/x.go\n"})); err == nil {
		t.Fatal("汚れた go/ で鍵ができた")
	}
}

func TestNoKeyWhenToolMissing(t *testing.T) {
	e := fakeEnv(nil)
	e.Chrome = func() (string, error) { return "", errors.New("無い") }
	if _, err := Compute(e); err == nil {
		t.Fatal("Chrome 無しで鍵ができた")
	}
	e = fakeEnv(nil)
	e.Web = func(n string) string {
		if n == "cwebp" {
			return ""
		}
		return "/" + n
	}
	if _, err := Compute(e); err == nil {
		t.Fatal("cwebp 無しで鍵ができた")
	}
	e = fakeEnv(map[string]string{"ffprobe -version": ""})
	if _, err := Compute(e); err == nil {
		t.Fatal("ffprobe の版が空で鍵ができた")
	}
}

func TestFfprobeFollowsFfmpegDir(t *testing.T) {
	if got := ffprobeOf("/opt/bin/ffmpeg"); got != "/opt/bin/ffprobe" {
		t.Fatal(got)
	}
}

func TestMatches(t *testing.T) {
	f := filepath.Join(t.TempDir(), "k")
	if Matches(f, "x") {
		t.Fatal("ファイル無しで当たった")
	}
	os.WriteFile(f, []byte("x\n"), 0o644)
	if !Matches(f, "x") || Matches(f, "y") {
		t.Fatal("比べ方が違う")
	}
}
