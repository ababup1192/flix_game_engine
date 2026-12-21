package snd

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"github.com/ababup1192/flix_game_engine/go/internal/opreg"
	"github.com/ababup1192/flix_game_engine/go/internal/wavfile"
)

const externalDir = "build/licensed-audio/"

var audioID = regexp.MustCompile(`^[a-zA-Z0-9_][a-zA-Z0-9_-]{0,95}$`)

type externalSource struct{ Path, Hash string }
type externalReceipt struct {
	Hash    string
	Sources map[string]string
}
type audioLibrary struct {
	Sources map[string]externalSource
	Outputs map[string]externalReceipt
}

func audioHash(b []byte) string { return fmt.Sprintf("%x", sha256.Sum256(b)) }

func audioRealPath(p string) (string, error) {
	path, err := filepath.Abs(p)
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(path)
}

func audioInside(base, p string) bool {
	rel, err := filepath.Rel(base, p)
	return err == nil && filepath.IsLocal(rel)
}

func openLibrary(game string) (audioLibrary, string, error) {
	root, err := audioRealPath(game)
	if err != nil {
		return audioLibrary{}, "", err
	}
	home, err := filepath.Abs(fgehome.Home())
	if err != nil {
		return audioLibrary{}, "", err
	}
	if err = os.MkdirAll(home, 0700); err != nil {
		return audioLibrary{}, "", err
	}
	home, err = audioRealPath(home)
	if err != nil {
		return audioLibrary{}, "", err
	}
	dir := filepath.Join(home, "audio-libraries")
	if audioInside(root, dir) {
		return audioLibrary{}, "", fmt.Errorf("FGE_HOME はゲームの外にしてください")
	}
	if err = os.Mkdir(dir, 0700); err != nil && !os.IsExist(err) {
		return audioLibrary{}, "", err
	}
	if fi, e := os.Lstat(dir); e != nil || !fi.IsDir() {
		return audioLibrary{}, "", fmt.Errorf("audio-libraries は通常のディレクトリが必要です")
	}
	path := filepath.Join(dir, audioHash([]byte(root))+".json")
	lib := audioLibrary{map[string]externalSource{}, map[string]externalReceipt{}}
	st, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return lib, path, nil
	}
	if err != nil || !st.Mode().IsRegular() {
		return lib, path, fmt.Errorf("外部音源の登録ファイルが不正です")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return lib, path, err
	}
	if json.Unmarshal(data, &lib) != nil || lib.Sources == nil || lib.Outputs == nil {
		return lib, path, fmt.Errorf("外部音源の登録ファイルを読めません")
	}
	return lib, path, nil
}

func privateWrite(path string, b []byte) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".audio-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(b)
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}
func (lib audioLibrary) save(path string) error {
	b, err := json.Marshal(lib)
	if err != nil {
		return err
	}
	return privateWrite(path, b)
}

func externalBytes(game string, src externalSource) ([]byte, error) {
	path, err := audioRealPath(src.Path)
	if err != nil || path != src.Path {
		return nil, fmt.Errorf("登録した WAV が移動または変更されています")
	}
	root, err := audioRealPath(game)
	if err != nil || audioInside(root, path) || !strings.EqualFold(filepath.Ext(path), ".wav") {
		return nil, fmt.Errorf("ゲームの外にある WAV を指定してください")
	}
	st, err := os.Lstat(path)
	if err != nil || !st.Mode().IsRegular() || st.Size() > 64<<20 {
		return nil, fmt.Errorf("64 MiB 以下の通常の WAV が必要です")
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	if src.Hash != "" && audioHash(b) != src.Hash {
		return nil, fmt.Errorf("元の WAV が変わりました。利用条件を確認して登録し直してください")
	}
	return b, nil
}

func cmdLibrary(out *strings.Builder, game string, args []string, asJSON bool) error {
	lib, path, err := openLibrary(game)
	if err != nil {
		return err
	}
	if len(args) == 1 && args[0] == "list" {
		ids := []string{}
		for id := range lib.Sources {
			ids = append(ids, id)
		}
		sort.Strings(ids)
		if asJSON {
			b, _ := json.Marshal(ids)
			fmt.Fprintln(out, string(b))
		} else {
			for _, id := range ids {
				fmt.Fprintln(out, id)
			}
		}
		return nil
	}
	if len(args) < 2 || !audioID.MatchString(args[1]) {
		return fmt.Errorf("snd library add <ID> <WAV> --allow-web / list / remove <ID>。ID は半角英数字・_・-（先頭 - 不可）")
	}
	id := args[1]
	switch {
	case args[0] == "add" && len(args) == 4 && args[3] == "--allow-web":
		p := args[2]
		if !filepath.IsAbs(p) {
			p = filepath.Join(game, p)
		}
		real, e := audioRealPath(p)
		if e != nil {
			return e
		}
		src := externalSource{Path: real}
		data, e := externalBytes(game, src)
		if e != nil {
			return e
		}
		clip, e := wavfile.ReadHeader(data)
		if e != nil || clip.Bits != 16 || clip.Frames < 2 || clip.SampleRate < 8000 || clip.SampleRate > 192000 {
			return fmt.Errorf("PCM16 mono/stereo・8〜192 kHz の WAV を指定してください")
		}
		src.Hash = audioHash(data)
		if old, ok := lib.Sources[id]; ok {
			if old != src {
				return fmt.Errorf("ID %s は登録済みです。変更時は remove してから追加してください", id)
			}
		} else {
			lib.Sources[id] = src
		}
	case args[0] == "remove" && len(args) == 2:
		if _, ok := lib.Sources[id]; !ok {
			return fmt.Errorf("%s は未登録です", id)
		}
		delete(lib.Sources, id)
		for target, r := range lib.Outputs {
			if _, ok := r.Sources[id]; ok {
				delete(lib.Outputs, target)
			}
		}
	default:
		return fmt.Errorf("利用条件を確認した WAV だけ snd library add <ID> <WAV> --allow-web で登録してください")
	}
	if err = lib.save(path); err != nil {
		return err
	}
	if asJSON {
		b, _ := json.Marshal(id)
		fmt.Fprintln(out, string(b))
	} else {
		fmt.Fprintln(out, id)
	}
	return nil
}

func usesExternal(s *spec) bool {
	for _, v := range s.Voices {
		if len(v.Ops) > 0 && v.Ops[0].Name == "external" {
			return true
		}
	}
	return false
}
func licensedPath(game, rel string, create bool) (string, error) {
	name, ok := strings.CutPrefix(rel, externalDir)
	if !ok || !strings.HasSuffix(name, ".wav") || !audioID.MatchString(strings.TrimSuffix(name, ".wav")) {
		return "", fmt.Errorf("外部音源は build/licensed-audio/<ID>.wav に書き出してください")
	}
	dir, err := audioRealPath(game)
	if err != nil {
		return "", err
	}
	for _, part := range []string{"build", "licensed-audio"} {
		dir = filepath.Join(dir, part)
		if create {
			if e := os.Mkdir(dir, 0700); e != nil && !os.IsExist(e) {
				return "", e
			}
		}
		st, e := os.Lstat(dir)
		if !create && os.IsNotExist(e) {
			continue
		}
		if e != nil || !st.IsDir() {
			return "", fmt.Errorf("外部音源の出力先にはリンクを使えません")
		}
	}
	path := filepath.Join(dir, name)
	if st, e := os.Lstat(path); !os.IsNotExist(e) && (e != nil || !st.Mode().IsRegular()) {
		return "", fmt.Errorf("外部音源の出力先が不正です")
	}
	return path, nil
}

func saveExternal(game, rel string, data []byte, sources map[string]string) error {
	lib, file, err := openLibrary(game)
	if err != nil {
		return err
	}
	for id, hash := range sources {
		if lib.Sources[id].Hash != hash {
			return fmt.Errorf("登録が変わりました。再ビルドしてください")
		}
	}
	path, err := licensedPath(game, rel, true)
	if err != nil {
		return err
	}
	if err = privateWrite(path, data); err != nil {
		return err
	}
	lib.Outputs[rel] = externalReceipt{audioHash(data), sources}
	return lib.save(file)
}

func VerifyLicensedSound(game, rel string) error { _, err := ReadLicensedSound(game, rel); return err }

func ReadLicensedSound(game, rel string) ([]byte, error) {
	path, err := licensedPath(game, rel, false)
	if err != nil {
		return nil, err
	}
	lib, _, err := openLibrary(game)
	if err != nil {
		return nil, err
	}
	r := lib.Outputs[rel]
	if len(r.Sources) == 0 {
		return nil, fmt.Errorf("%s は snd build で再生成してください", rel)
	}
	for id, h := range r.Sources {
		src, ok := lib.Sources[id]
		if !ok || src.Hash != h {
			return nil, fmt.Errorf("外部音源 %s の登録を確認してください", id)
		}
		if _, err = externalBytes(game, src); err != nil {
			return nil, err
		}
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	if audioHash(b) != r.Hash {
		return nil, fmt.Errorf("%s が変わりました。snd build で再生成してください", rel)
	}
	return b, nil
}

func genExternal(c *rctx, a opreg.Args) (sourceOut, error) {
	id := a.Str("id")
	if c.external == nil {
		return sourceOut{}, fmt.Errorf("外部音源は snd build 専用です")
	}
	lib, _, err := openLibrary(c.workRoot)
	if err != nil {
		return sourceOut{}, err
	}
	src, ok := lib.Sources[id]
	if !ok {
		return sourceOut{}, fmt.Errorf("外部音源 %q はこのゲームに未登録です", id)
	}
	b, err := externalBytes(c.workRoot, src)
	if err != nil {
		return sourceOut{}, err
	}
	clip, err := DecodeWAV(b)
	if err != nil {
		return sourceOut{}, err
	}
	if clip.Frames() < 2 || clip.Rate < 8000 || clip.Rate > 192000 {
		return sourceOut{}, fmt.Errorf("%s: WAV が不正です", id)
	}
	c.external[id] = src.Hash
	return renderSample(c, a, clip)
}
