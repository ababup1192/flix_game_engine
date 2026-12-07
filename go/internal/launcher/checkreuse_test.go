package launcher

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
)

func checkTarget(t *testing.T) (*Launcher, string, func() string) {
	t.Helper()
	l, calls, out := newTestLauncher(t, "")
	os.WriteFile(filepath.Join(l.Root, "flix.toml"), []byte("[package]\n"), 0o644)
	os.MkdirAll(filepath.Join(l.Root, "src"), 0o755)
	os.WriteFile(filepath.Join(l.Root, "src", "A.flix"), []byte("mod A {}\n"), 0o644)
	return l, calls, func() string { s := out.String(); out.Reset(); return s }
}

func TestCheckWithSameSigDoesNotCallFlixAgain(t *testing.T) {
	l, calls, _ := checkTarget(t)
	l.Check(nil)
	l.Check(nil)
	if got := readCalls(t, calls); len(got) != 1 {
		t.Errorf("同じ入力で bin/flix を %d 回呼んだ: %q", len(got), got)
	}
}

func TestCheckReuseSaysSoAndKeepsExitCode(t *testing.T) {
	l, _, out := checkTarget(t)
	checkfp.WriteRecord(l.Root, l.Root, &checkfp.Record{
		Dir: l.Root, Sig: checkfp.Sig(l.Root, checkfp.Scan(l.Root, nil), l.checkBin()),
		Code: 1, At: time.Now().UnixNano(), Summary: "NG 3 件\n", Source: "stop",
	})
	code := l.Check(nil)
	got := out()
	if code != 1 || !strings.Contains(got, "fingerprint が前と同じ") || !strings.Contains(got, "NG 3 件") {
		t.Errorf("code=%d out=%q", code, got)
	}
}

func TestCheckFreshRunsAgain(t *testing.T) {
	l, calls, _ := checkTarget(t)
	l.Check(nil)
	l.Check(map[string]string{"FRESH": "1"})
	if got := readCalls(t, calls); len(got) != 2 {
		t.Errorf("FRESH=1 で流し直さなかった: %q", got)
	}
}

func TestCheckChangedSourceRunsAgain(t *testing.T) {
	l, calls, _ := checkTarget(t)
	l.Check(nil)
	os.WriteFile(filepath.Join(l.Root, "src", "A.flix"), []byte("mod B {}\n"), 0o644)
	l.Check(nil)
	if got := readCalls(t, calls); len(got) != 2 {
		t.Errorf("中身が変わったのに流さなかった: %q", got)
	}
}

func TestCheckLogNewerThanRecordIsNotReused(t *testing.T) {
	l, calls, _ := checkTarget(t)
	l.Check(nil)
	later := time.Now().Add(time.Hour)
	os.Chtimes(l.checkLogPath(), later, later)
	l.Check(nil)
	if got := readCalls(t, calls); len(got) != 2 {
		t.Errorf("記録より新しい check.log を使い回した: %q", got)
	}
}

func TestCheckReuseAdvancesRecordTime(t *testing.T) {
	l, _, _ := checkTarget(t)
	l.Check(nil)
	rec := checkfp.ReadRecord(l.Root, l.Root)
	rec.At -= int64(time.Hour)
	checkfp.WriteRecord(l.Root, l.Root, rec)
	before := rec.At
	l.Check(nil)
	if after := checkfp.ReadRecord(l.Root, l.Root).At; after <= before {
		t.Errorf("使い回しても記録の時刻が進まない")
	}
}

func TestCheckWritesRecordWithFiles(t *testing.T) {
	l, _, _ := checkTarget(t)
	l.Check(nil)
	rec := checkfp.ReadRecord(l.Root, l.Root)
	if rec == nil || rec.Source != "manual" || rec.Files["src/A.flix"] == "" {
		t.Errorf("流した結果が記録に書かれていない: %+v", rec)
	}
}

func TestCheckWaitsForHeldLockThenReusesTheRecord(t *testing.T) {
	l, calls, _ := checkTarget(t)
	lk, _ := checkfp.TryLock(l.Root)
	go func() {
		time.Sleep(300 * time.Millisecond)
		os.MkdirAll(filepath.Dir(l.checkLogPath()), 0o755)
		os.WriteFile(l.checkLogPath(), nil, 0o644)
		l.writeCheckRecord(checkfp.Scan(l.Root, nil), checkfp.Sig(l.Root, checkfp.Scan(l.Root, nil), l.checkBin()), 0, "OK\n")
		lk.Release()
	}()
	l.Check(nil)
	if got := readCalls(t, calls); len(got) != 0 {
		t.Errorf("鍵を待って記録を使い回すはずが bin/flix を呼んだ: %q", got)
	}
}

func TestDeclTipGoesBeforeTheFixEverythingLine(t *testing.T) {
	got := withTipBeforeLastLine("[check] NG 2 件\n→ 次の check の前に 2 件を全部直す（…）\n", "誤りの行（src/A.flix:3）を含む宣言を読む")
	if !strings.HasSuffix(got, "誤りの行（src/A.flix:3）を含む宣言を読む\n→ 次の check の前に 2 件を全部直す（…）\n") {
		t.Errorf("got %q", got)
	}
}
