package bgm

import (
	"encoding/binary"
	"encoding/json"
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
)

const engineRoot = "../../.."

// wav は hz を 1 秒ごとに切り替える 16bit モノラルの WAV。
func wav(gain float64, hz ...float64) []byte {
	const rate = 8000
	var body []byte
	for s, f := range hz {
		for i := range rate {
			v := gain * math.Sin(2*math.Pi*f*float64(i)/rate) * (0.4 + 0.6*float64((s*3)%5)/4)
			body = binary.LittleEndian.AppendUint16(body, uint16(int16(v*32000)))
		}
	}
	h := []byte("RIFF")
	h = binary.LittleEndian.AppendUint32(h, uint32(36+len(body)))
	h = append(h, "WAVEfmt "...)
	h = binary.LittleEndian.AppendUint32(h, 16)
	h = binary.LittleEndian.AppendUint16(h, 1)
	h = binary.LittleEndian.AppendUint16(h, 1)
	h = binary.LittleEndian.AppendUint32(h, rate)
	h = binary.LittleEndian.AppendUint32(h, rate*2)
	h = binary.LittleEndian.AppendUint16(h, 2)
	h = binary.LittleEndian.AppendUint16(h, 16)
	h = append(h, "data"...)
	h = binary.LittleEndian.AppendUint32(h, uint32(len(body)))
	return append(h, body...)
}

func put(t *testing.T, root, name string, data []byte) {
	t.Helper()
	p := filepath.Join(root, name)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, data, 0o644); err != nil {
		t.Fatal(err)
	}
}

// game は project.json と src を持つゲーム。baseline は作った時の印。
func game(t *testing.T, sounds, bgmInitial string) string {
	t.Helper()
	root := t.TempDir()
	put(t, root, "project.json", []byte(`{"sounds": [`+sounds+`]}`))
	put(t, root, "flix.toml", []byte("x"))
	put(t, root, "src/Main.flix", []byte("x"))
	put(t, root, "assets/a.json", []byte("{}"))
	if bgmInitial != "" {
		if err := plugins.StartTemplate(root, "", bgmInitial); err != nil {
			t.Fatal(err)
		}
	}
	return root
}

const town = `{"name": "bgm_town", "path": "atelier/bgm/bgm_town.wav", "looping": true}`

func problemsOf(t *testing.T, root string) string {
	t.Helper()
	ps, _, err := Problems(root)
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(ps, "\n")
}

func starterWAV(t *testing.T) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(engineRoot, "templates/rpg-starter/assets/bgm/bgm_village.wav"))
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func TestNewGameWithoutBgmIsStopped(t *testing.T) {
	if got := problemsOf(t, game(t, "", "old")); !strings.Contains(got, PlanFile) {
		t.Fatalf("計画なしを止めない: %q", got)
	}
}

func TestOwnSongWithBriefPasses(t *testing.T) {
	root := game(t, town, "old")
	put(t, root, "atelier/bgm/bgm_town.wav", wav(0.5, 220, 330, 440, 262))
	if err := Plan(root, []string{"bgm_town=昼の広場。ゆったりした木管と爪弾き"}); err != nil {
		t.Fatal(err)
	}
	if got := problemsOf(t, root); got != "" {
		t.Fatalf("自作の曲を止めた: %s", got)
	}
}

func TestStarterSongIsStoppedEvenWithBrief(t *testing.T) {
	root := game(t, town, "old")
	put(t, root, "atelier/bgm/bgm_town.wav", starterWAV(t))
	if err := Plan(root, []string{"bgm_town=昼の広場。ゆったりした木管と爪弾き"}); err != nil {
		t.Fatal(err)
	}
	if got := problemsOf(t, root); !strings.Contains(got, "スターターの曲") {
		t.Fatalf("名前を替えたスターターの曲を通した: %q", got)
	}
}

func TestStarterSongIsReportedInOldGames(t *testing.T) {
	root := game(t, town, "")
	put(t, root, "atelier/bgm/bgm_town.wav", starterWAV(t))
	ps, required, err := Problems(root)
	if err != nil || required || len(ps) != 1 {
		t.Fatalf("前の版のゲーム: required=%v problems=%v err=%v", required, ps, err)
	}
}

func TestOldGameWithOwnSongNeedsNoPlan(t *testing.T) {
	root := game(t, town, "")
	put(t, root, "atelier/bgm/bgm_town.wav", wav(0.5, 220, 330))
	if got := problemsOf(t, root); got != "" {
		t.Fatalf("前の版のゲームに計画を求めた: %s", got)
	}
}

func TestNoneWithReasonPassesOnlyWithoutSongs(t *testing.T) {
	root := game(t, "", "old")
	if err := Plan(root, []string{"none=環境音だけで緊張を作るホラーのため"}); err != nil {
		t.Fatal(err)
	}
	if got := problemsOf(t, root); got != "" {
		t.Fatalf("理由のある BGM なしを止めた: %s", got)
	}
}

func TestSilentSongIsStopped(t *testing.T) {
	root := game(t, town, "old")
	put(t, root, "atelier/bgm/bgm_town.wav", wav(0, 220))
	if err := Plan(root, []string{"bgm_town=昼の広場。ゆったりした木管と爪弾き"}); err != nil {
		t.Fatal(err)
	}
	if got := problemsOf(t, root); !strings.Contains(got, "無音") {
		t.Fatalf("無音の曲を通した: %q", got)
	}
}

func TestShortBriefIsRefused(t *testing.T) {
	if err := Plan(t.TempDir(), []string{"bgm_town=町の曲"}); err == nil {
		t.Fatal("短い説明を受け付けた")
	}
}

func TestVolumeChangeIsStillTheSameSong(t *testing.T) {
	a, errA := ProfileOf("a", wav(0.8, 220, 330, 440))
	b, errB := ProfileOf("b", wav(0.3, 220, 330, 440))
	if errA != nil || errB != nil || !sameSong(a, b) {
		t.Fatalf("音量だけ違う同じ曲を別の曲とみなした: %v %v", errA, errB)
	}
}

func TestDifferentMelodyIsAnotherSong(t *testing.T) {
	a, _ := ProfileOf("a", wav(0.8, 220, 330, 440))
	b, _ := ProfileOf("b", wav(0.8, 262, 392, 294))
	if sameSong(a, b) {
		t.Fatal("旋律の違う曲を同じ曲とみなした")
	}
}

// 指紋の表は、templates が配る曲を全部持つ。足りなければ FGE_UPDATE_BGM=1 で書き足す
// （FGE_BGM_EXTRA に WAV の道を渡すと、もう配っていない曲も残せる）。
func TestStarterSongsCoverEveryTemplate(t *testing.T) {
	known, err := starterSongs()
	if err != nil {
		t.Fatal(err)
	}
	type src struct{ label, path string }
	var srcs []src
	projects, _ := filepath.Glob(filepath.Join(engineRoot, "templates/*/project.json"))
	for _, p := range projects {
		root := filepath.Dir(p)
		songs, err := Songs(root)
		if err != nil {
			t.Fatal(err)
		}
		for _, s := range songs {
			srcs = append(srcs, src{filepath.Base(root) + "/" + s.Name, filepath.Join(root, s.Path)})
		}
	}
	update := os.Getenv("FGE_UPDATE_BGM") != ""
	if x := os.Getenv("FGE_BGM_EXTRA"); update && x != "" {
		srcs = append(srcs, src{"game-starter/bgm_field", x})
	}
	for _, s := range srcs {
		data, err := os.ReadFile(s.path)
		if err != nil {
			t.Fatal(err)
		}
		p, err := ProfileOf(s.label, data)
		if err != nil {
			t.Fatal(err)
		}
		found := false
		for _, k := range known {
			found = found || sameSong(p, k)
		}
		if !found && update {
			known = append(known, p)
		} else if !found {
			t.Errorf("%s が starter_songs.json に無い（FGE_UPDATE_BGM=1 go test ./internal/bgm）", s.label)
		}
	}
	if update {
		b, _ := json.Marshal(known)
		put(t, ".", "starter_songs.json", append(b, '\n'))
	}
}

// スターターには曲を入れない（入れると、そのまま使ったゲームができる）。
func TestGameStartersShipNoBgm(t *testing.T) {
	for _, n := range []string{"game-starter", "game-starter-3d"} {
		songs, err := Songs(filepath.Join(engineRoot, "templates", n))
		if err != nil || len(songs) != 0 {
			t.Errorf("%s に曲が入っている: %v %v", n, songs, err)
		}
	}
}
