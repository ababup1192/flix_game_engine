package flixlintpin

import (
	"testing"

	"github.com/ababup1192/flixlint/go/launch"

	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
)

func TestHooksFlixlintVersionMatchesLauncher(t *testing.T) {
	r, err := hooks.LoadRules("../../..")
	if err != nil {
		t.Fatal(err)
	}
	if r.Flixlint.FlixlintVersion == nil || *r.Flixlint.FlixlintVersion != launch.Version {
		t.Fatalf("hooks.json の flixlintVersion = %v, launch.Version = %s", r.Flixlint.FlixlintVersion, launch.Version)
	}
}
