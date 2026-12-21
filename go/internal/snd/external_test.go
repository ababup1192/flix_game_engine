package snd

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

func TestExternalLibrary(t *testing.T) {
	game := t.TempDir()
	t.Setenv("FGE_HOME", t.TempDir())
	src := filepath.Join(t.TempDir(), "example.wav")
	raw, err := soundbank.Sample("wood01")
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(src, raw, 0600); err != nil {
		t.Fatal(err)
	}
	var out, errs strings.Builder
	add := []string{"library", "add", "wood01", src}
	if Run(&out, &errs, engineRoot, game, add, false) == 0 {
		t.Fatal("未確認の素材を登録")
	}
	if Run(&out, &errs, engineRoot, game, append(add, "--allow-web"), false) != 0 {
		t.Fatal(errs.String())
	}
	out.Reset()
	if Run(&out, &errs, engineRoot, game, []string{"library", "list"}, false) != 0 || out.String() != "wood01\n" {
		t.Fatal(out.String())
	}
	rel := externalDir + "hit.wav"
	specText := `{"target":"` + rel + `","voices":[{"ops":[` + registry["external"].Example + `]}],"post":[{"finish":{}},{"normalize":{}}]}`
	s := mustSpec(t, specText)
	if _, err := buildSpec(engineRoot, t.TempDir(), s, buildOptions{}); err == nil {
		t.Fatal("別ゲームで登録を使用")
	}
	if _, err := buildSpec(engineRoot, game, mustSpec(t, strings.Replace(specText, rel, "atelier/hit.wav", 1)), buildOptions{}); err == nil {
		t.Fatal("公開用のパスに出力")
	}
	if err = os.WriteFile(filepath.Join(game, "hit.sndsrc.json"), []byte(specText), 0600); err != nil {
		t.Fatal(err)
	}
	if Run(&out, &errs, engineRoot, game, []string{"snap", "hit.sndsrc.json"}, false) == 0 {
		t.Fatal("snap が外部 WAV を保存")
	}
	br, err := buildSpec(engineRoot, game, s, buildOptions{})
	if err != nil {
		t.Fatal(err)
	}
	if !br.Wrote {
		t.Fatal(br.summary())
	}
	if _, err = os.Stat(filepath.Join(game, "debug")); !os.IsNotExist(err) {
		t.Fatal("外部 WAV の検査用コピーが残る")
	}
	got, err := ReadLicensedSound(game, rel)
	if err != nil || bytes.Equal(raw, got) {
		t.Fatalf("加工済み WAV が必要: %v", err)
	}
	dest := filepath.Join(game, rel)
	if err = os.WriteFile(dest, raw, 0600); err != nil {
		t.Fatal(err)
	}
	if VerifyLicensedSound(game, rel) == nil {
		t.Fatal("差し替えを受理")
	}
	if err = os.WriteFile(dest, got, 0600); err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(src, got, 0600); err != nil {
		t.Fatal(err)
	}
	if VerifyLicensedSound(game, rel) == nil {
		t.Fatal("原音変更を受理")
	}
	if err = os.WriteFile(src, raw, 0600); err != nil {
		t.Fatal(err)
	}
	if Run(&out, &errs, engineRoot, game, []string{"library", "remove", "wood01"}, false) != 0 {
		t.Fatal(errs.String())
	}
	if VerifyLicensedSound(game, rel) == nil {
		t.Fatal("解除後に出力を許可")
	}
}

func TestExternalLink(t *testing.T) {
	game := t.TempDir()
	if err := os.Symlink(t.TempDir(), filepath.Join(game, "build")); err != nil {
		t.Skip(err)
	}
	if _, err := licensedPath(game, externalDir+"hit.wav", true); err == nil {
		t.Fatal("リンク先へ書き込める")
	}
}
