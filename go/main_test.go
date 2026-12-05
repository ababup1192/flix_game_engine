package main

import (
	"os"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp/cdptest"
)

func TestMain(m *testing.M) {
	cdptest.RunFakeChromeIfAsked()
	os.Exit(m.Run())
}
