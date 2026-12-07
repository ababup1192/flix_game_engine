package launcher

import (
	"os"
	"path/filepath"
	"strconv"
	"testing"
)

// 落ちた全文は連番で残り、最新 20 本を超えたら古い順に消える。
func TestKeepFailedCheckLogKeepsLatest(t *testing.T) {
	dir := t.TempDir()
	log := filepath.Join(dir, "check.log")
	for i := 1; i <= maxKeptCheckLogs+3; i++ {
		if err := os.WriteFile(log, []byte("run "+strconv.Itoa(i)), 0o644); err != nil {
			t.Fatal(err)
		}
		keepFailedCheckLog(log)
	}
	kept, _ := filepath.Glob(filepath.Join(dir, "check.*.log"))
	if len(kept) != maxKeptCheckLogs {
		t.Fatalf("%d 本残っている", len(kept))
	}
	if _, err := os.Stat(filepath.Join(dir, "check.1.log")); err == nil {
		t.Error("一番古い物が残っている")
	}
	data, err := os.ReadFile(filepath.Join(dir, "check."+strconv.Itoa(maxKeptCheckLogs+3)+".log"))
	if err != nil || string(data) != "run "+strconv.Itoa(maxKeptCheckLogs+3) {
		t.Errorf("最新の全文が残っていない: %q %v", data, err)
	}
}
