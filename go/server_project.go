package main

import (
	"archive/zip"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/status"
	"github.com/ababup1192/flix_game_engine/go/internal/useengine"
)

// WhyNot: Git for Windows がリンクを通常ファイルに展開した場合も、追跡中のソースを上書きしない。
// クライアントとサーバーは shared/ の同じファイルを読み、同時ビルドは別々のディレクトリで進める。
func prepareServerProject(serverDir, engineDir string) (string, func(), error) {
	tmp, err := os.MkdirTemp("", "fge-server-*")
	if err != nil {
		return "", nil, err
	}
	cleanup := func() { _ = os.RemoveAll(tmp) }
	stage := filepath.Join(tmp, filepath.Base(serverDir))
	err = stageServerProject(serverDir, engineDir, stage)
	if err != nil {
		cleanup()
		return "", nil, err
	}
	return stage, cleanup, nil
}

func stageServerProject(project, engine, stage string) error {
	for _, name := range []string{"flix.toml", "packages.lock", "src", "test", "resources", "lib"} {
		src := filepath.Join(project, name)
		if _, err := os.Stat(src); err != nil {
			if errors.Is(err, os.ErrNotExist) && name != "flix.toml" && name != "src" {
				continue
			}
			return err
		}
		if err := stageServerTree(src, filepath.Join(stage, name), project, nil); err != nil {
			return err
		}
	}
	for _, name := range []string{"cache", "external"} {
		src := filepath.Join(engine, "lib", name)
		dst := filepath.Join(stage, "lib", name)
		if !dirExists(dst) && dirExists(src) {
			if err := stageServerTree(src, dst, project, nil); err != nil {
				return err
			}
		}
	}
	return seedServerEngine(stage, engine)
}

var serverPackageVersion = regexp.MustCompile(`(?m)^version[[:blank:]]*=[[:blank:]]*"([^"]+)"`)

func seedServerEngine(stage, engine string) error {
	manifest, err := os.ReadFile(filepath.Join(stage, "flix.toml"))
	if err != nil {
		return err
	}
	pin, ok := status.EnginePinOf(string(manifest))
	if !ok {
		return nil
	}
	dir := filepath.Join(stage, "lib", "github", "ababup1192", "flix_game_engine", pin)
	stem := filepath.Join(dir, "flix_game_engine-"+pin)
	// WhyNot: 同じ版でも手元のビルドと lock のハッシュが違うことがある。
	// lock があれば Flix にその依存の解決を任せる。
	if fileExists(stem+".fpkg") || fileExists(stem+".toml") || fileExists(filepath.Join(stage, "packages.lock")) {
		return nil
	}
	pkg, err := useengine.FindFpkg(engine)
	if err != nil {
		return nil
	}
	archive, err := zip.OpenReader(pkg)
	if err != nil {
		return err
	}
	defer archive.Close()
	metadata, err := fs.ReadFile(&archive.Reader, "flix.toml")
	if err != nil {
		return err
	}
	version := serverPackageVersion.FindSubmatch(metadata)
	if len(version) != 2 || string(version[1]) != pin {
		return nil
	}
	if err := copyFile(pkg, stem+".fpkg"); err != nil {
		return err
	}
	return os.WriteFile(stem+".toml", metadata, 0o644)
}

func stageServerTree(src, dst, project string, parents []os.FileInfo) error {
	info, err := os.Stat(src)
	if err != nil {
		return err
	}
	if !info.IsDir() {
		if !info.Mode().IsRegular() {
			return fmt.Errorf("サーバーのビルドで扱えないファイルです: %s", src)
		}
		if filepath.Dir(src) == filepath.Join(project, "src", "Shared") && filepath.Ext(src) == ".flix" && info.Size() < 256 {
			b, err := os.ReadFile(src)
			if err != nil {
				return err
			}
			target := "../../../shared/" + filepath.Base(src)
			if strings.TrimSpace(string(b)) == target {
				src = filepath.Join(filepath.Dir(project), "shared", filepath.Base(src))
			}
		}
		return copyFile(src, dst)
	}
	for _, p := range parents {
		if os.SameFile(info, p) {
			return fmt.Errorf("フォルダのリンクが循環しています: %s", src)
		}
	}
	entries, err := os.ReadDir(src)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(dst, 0o755); err != nil {
		return err
	}
	parents = append(parents, info)
	for _, entry := range entries {
		if err := stageServerTree(filepath.Join(src, entry.Name()), filepath.Join(dst, entry.Name()), project, parents); err != nil {
			return err
		}
	}
	return nil
}
