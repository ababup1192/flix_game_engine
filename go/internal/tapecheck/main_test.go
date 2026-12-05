package tapecheck

import (
	"os"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/tape/ffmpegtest"
)

func TestMain(m *testing.M) {
	os.Exit(ffmpegtest.Main(m.Run))
}
