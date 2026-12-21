package capturesize

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestSplitResolutionPreservesArguments(t *testing.T) {
	for _, args := range [][]string{
		{"main", "--resolution", "1920x1200", "FGE_GPU=off"},
		{"--resolution=1920X1200", "main", "FGE_GPU=off"},
	} {
		size, rest, err := Split(args)
		if err != nil || size != (Size{1920, 1200}) || !slices.Equal(rest, []string{"main", "FGE_GPU=off"}) {
			t.Fatalf("%v: %v %v %v", args, size, rest, err)
		}
	}
}

func TestSplitRejectsInvalidResolution(t *testing.T) {
	for _, args := range [][]string{
		{"--resolution"},
		{"--resolution", "0x600"},
		{"--resolution", "1920"},
		{"--resolution", "1920x-4"},
		{"--resolution", "9000x1200"},
		{"--resolution", "1920x9999999999999999999999999"},
		{"--resolution", "640x480", "--resolution=640x480"},
	} {
		if _, _, err := Split(args); err == nil {
			t.Errorf("accepted %v", args)
		}
	}
}

func TestMissingResolutionKeepsGameDefaultWithoutReadingProject(t *testing.T) {
	s, _, _ := Split([]string{"main"})
	if scale, err := s.Scale(t.TempDir()); scale != "" || err != nil {
		t.Fatalf("%q %v", scale, err)
	}
}

func TestScaleUsesDesignNotWindowSize(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"designWidth":480,"designHeight":300,"windowWidth":960,"windowHeight":600}`), 0644); err != nil {
		t.Fatal(err)
	}
	if scale, err := (Size{1920, 1200}).Scale(root); scale != "4" || err != nil {
		t.Fatalf("%q %v", scale, err)
	}
}

func TestScaleRejectsDifferentAspectAndFractionalScale(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"designWidth":480,"designHeight":300}`), 0644); err != nil {
		t.Fatal(err)
	}
	for _, s := range []Size{{1920, 1080}, {960, 900}, {720, 450}, {240, 150}} {
		if _, err := s.Scale(root); err == nil {
			t.Errorf("accepted %v", s)
		}
	}
}
