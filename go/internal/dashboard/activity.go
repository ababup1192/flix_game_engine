package dashboard

import (
	"os"
	"path/filepath"
	"strings"
	"time"
)

// Keep the last successful build time outside the exporter work directory, which is reset on failure.
func stamp(dir, name string) {
	build := filepath.Join(dir, "build")
	if os.MkdirAll(build, 0755) != nil {
		return
	}
	f, err := os.CreateTemp(build, ".activity-")
	if err != nil {
		return
	}
	f.Close()
	if os.Rename(f.Name(), filepath.Join(build, name)) != nil {
		_ = os.Remove(f.Name())
	}
}

func RecordEdit(dir, cwd string, paths []string) {
	if _, err := os.Stat(filepath.Join(dir, "project.json")); err != nil {
		return
	}
	if cwd == "" {
		cwd = dir
	}
	for _, p := range paths {
		if !filepath.IsAbs(p) {
			p = filepath.Join(cwd, p)
		}
		rel, err := filepath.Rel(dir, p)
		if err != nil || !filepath.IsLocal(rel) {
			continue
		}
		top, _, _ := strings.Cut(filepath.ToSlash(rel), "/")
		switch top {
		case "assets", "src", "web", "project.json", "flix.toml", "flows", "plugins", "scenario":
			stamp(dir, "last-ai-edit")
			return
		}
	}
}

func activityTime(dir string, paths ...string) string {
	for _, name := range paths {
		if f, err := os.Lstat(filepath.Join(dir, "build", name)); err == nil && f.Mode().IsRegular() {
			return f.ModTime().UTC().Format(time.RFC3339)
		}
	}
	return ""
}
