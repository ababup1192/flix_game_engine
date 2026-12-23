package timelinevideo

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"sync"
)

// recipeVersion は作り方の版。この道具か engine の TimelineVideo の描き方（コマの選び方・画素の渡し方）を変えたら上げる。
const recipeVersion = "1"

var audioExts = map[string]bool{".wav": true, ".ogg": true, ".mp3": true, ".m4a": true, ".flac": true, ".aac": true, ".opus": true}

// 絵に効かない project.json の欄。知らない欄は指紋に入れる（撮り直しすぎる方が、古い絵を使うより安全）。
var notPicture = map[string]bool{"videos": true, "tasks": true, "sounds": true, "editor": true, "agentDocs": true, "precommit": true,
	"lint": true, "prebuild": true, "shots": true, "tape": true, "web": true, "plugins": true, "version": true}

// 絵に効かない FGE_ の環境変数。
var notPictureEnv = map[string]bool{"FGE_HOME": true, "FGE_BLENDER": true, "FGE_BLENDER_ANY": true, "FGE_PYTHON": true, "FGE_HEADLESS_AOT": true,
	"FGE_HEADLESS_FALLBACK": true, "FGE_HEADLESS_NARROW": true, "FGE_JAR_CACHE": true, "FGE_PREBUILT_JAR": true, "FGE_CAPTURE_SCALE": true}

// keyInput は区間を使い回してよいかを決める物。
type keyInput struct {
	Root          string
	Project       Project
	Decl          Decl
	Width, Height int
	JarManifest   string
	FFmpegVersion string
	Vars          map[string]string
	Environ       []string
}

// key は区間の置き場の名前（16 進 32 字）。
func (in keyInput) key() (string, error) {
	h := sha256.New()
	line := func(k, v string) { fmt.Fprintf(h, "%s\x00%s\x00", k, v) }
	line("recipe", recipeVersion)
	line("os", runtime.GOOS+"/"+runtime.GOARCH)
	line("jar", in.JarManifest)
	line("ffmpeg", in.FFmpegVersion)
	line("encoder", strings.Join(EncoderArgs(in.Decl, in.Width, in.Height), "\x01"))
	line("entry", in.Decl.Entry)
	line("fps", fmt.Sprint(in.Decl.FPS, in.Decl.Samples, segmentSeconds))
	var fields []string
	for k := range in.Project.raw {
		if !notPicture[k] && !strings.HasPrefix(k, "//") {
			fields = append(fields, k)
		}
	}
	sort.Strings(fields)
	for _, k := range fields {
		var v any
		if err := json.Unmarshal(in.Project.raw[k], &v); err != nil {
			return "", err
		}
		b, err := json.Marshal(v)
		if err != nil {
			return "", err
		}
		line("project."+k, string(b))
	}
	env := map[string]string{}
	for _, kv := range in.Environ {
		k, v, _ := strings.Cut(kv, "=")
		if (strings.HasPrefix(k, "FGE_") || strings.HasPrefix(k, "FLIX_GE_")) && !notPictureEnv[k] {
			env[k] = v
		}
	}
	for k, v := range in.Vars {
		env[k] = v
	}
	var names []string
	for k := range env {
		names = append(names, k)
	}
	sort.Strings(names)
	for _, k := range names {
		line("env."+k, env[k])
	}
	files, err := in.files()
	if err != nil {
		return "", err
	}
	sums, err := hashFiles(in.Root, files)
	if err != nil {
		return "", err
	}
	for i, f := range files {
		line(f, sums[i])
	}
	return hex.EncodeToString(h.Sum(nil))[:32], nil
}

// files は絵が読むファイル（ゲームの根からの道・/ 区切り・並べた順）。
func (in keyInput) files() ([]string, error) {
	set := map[string]bool{}
	if err := addTree(in.Root, "assets", set, 0); err != nil && !os.IsNotExist(err) {
		return nil, err
	}
	for _, t := range in.Project.Textures {
		set[filepath.ToSlash(filepath.Clean(t.Path))] = true
	}
	for _, f := range in.Project.Fonts {
		set[filepath.ToSlash(filepath.Clean(f.Path))] = true
	}
	for _, pattern := range in.Decl.Inputs {
		matches, err := filepath.Glob(filepath.Join(in.Root, filepath.FromSlash(pattern)))
		if err != nil {
			return nil, fmt.Errorf("inputs の %s が読めない: %w", pattern, err)
		}
		if len(matches) == 0 {
			return nil, fmt.Errorf("inputs の %s に当たるファイルが無い", pattern)
		}
		for _, m := range matches {
			rel, err := filepath.Rel(in.Root, m)
			if err != nil {
				return nil, err
			}
			if err := addTree(in.Root, rel, set, 0); err != nil {
				return nil, err
			}
		}
	}
	var out []string
	for f := range set {
		if !audioExts[strings.ToLower(filepath.Ext(f))] {
			out = append(out, f)
		}
	}
	sort.Strings(out)
	return out, nil
}

// addTree は rel の下のファイルを足す（symlink の先のフォルダも見る。輪は深さで止める）。
func addTree(root, rel string, set map[string]bool, depth int) error {
	if depth > 32 {
		return fmt.Errorf("%s: フォルダが深すぎる（symlink が輪になっていないか）", rel)
	}
	info, err := os.Stat(filepath.Join(root, rel))
	if err != nil {
		return err
	}
	if !info.IsDir() {
		set[filepath.ToSlash(filepath.Clean(rel))] = true
		return nil
	}
	entries, err := os.ReadDir(filepath.Join(root, rel))
	if err != nil {
		return err
	}
	for _, e := range entries {
		child := filepath.Join(rel, e.Name())
		if e.Type()&fs.ModeSymlink == 0 && !e.IsDir() {
			set[filepath.ToSlash(child)] = true
			continue
		}
		if err := addTree(root, child, set, depth+1); err != nil && !os.IsNotExist(err) {
			return err
		}
	}
	return nil
}

func hashFiles(root string, files []string) ([]string, error) {
	sums := make([]string, len(files))
	errs := make([]error, len(files))
	next := make(chan int)
	var wg sync.WaitGroup
	for range runtime.NumCPU() {
		wg.Go(func() {
			for i := range next {
				sums[i], errs[i] = hashFile(filepath.Join(root, filepath.FromSlash(files[i])))
			}
		})
	}
	for i := range files {
		next <- i
	}
	close(next)
	wg.Wait()
	for _, err := range errs {
		if err != nil {
			return nil, err
		}
	}
	return sums, nil
}

// hashFile は中身の指紋。宣言にあって置いていない絵は、無いことを指紋にする（ゲームは無いまま描く）。
func hashFile(path string) (string, error) {
	f, err := os.Open(path)
	if os.IsNotExist(err) {
		return "missing", nil
	}
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}
