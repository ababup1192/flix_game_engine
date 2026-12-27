package status

import (
	"strings"
	"testing"
)

func TestProvisionalFontIsShown(t *testing.T) {
	root := t.TempDir()
	write(t, root+"/project.json", `{"fonts": [{"name": "default", "provisional": true}]}`)
	if got := strings.Join(build(t, root), "\n"); !strings.Contains(got, "書体が仮") {
		t.Errorf("出ていない: %q", got)
	}
}

func TestUnmarkedFontAddsNoLine(t *testing.T) {
	root := t.TempDir()
	write(t, root+"/project.json", `{"fonts": [{"name": "default"}]}`)
	if got := strings.Join(build(t, root), "\n"); strings.Contains(got, "書体") {
		t.Errorf("余計な行: %q", got)
	}
}
